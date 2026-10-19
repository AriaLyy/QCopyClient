// Wire-shape adapter between the contract §2.4 message models and the hub's
// LAN gateway dialect.
//
// The gateway shares the contract envelope (`proto/type/msg_id/ts/payload`,
// messages.rs:14-22) and five business types, but for two of them it does NOT
// share the payload shape the kernel's models use. Verified against the hub:
//
//  * PUSH_CLIP **outbound** — `bridge.rs:170-191` reads FLAT keys off the
//    payload: `type`, `payload` (via `as_str()`), `data_b64`, `mime`,
//    `client_ts`. The contract model nests content in a `ClipBody` object under
//    `payload` (push_clip_payload.g.dart:19), so an un-adapted contract frame
//    reaches the hub as `payload: None` + `blob: None` — a silently EMPTY
//    record. The mini program's `protocol/upload.ts:64-73` confirms the flat
//    dialect.
//  * BROADCAST_CLIP **inbound** — `connection.rs:104-111` seals a whole
//    `ClipboardRecord` (domain/src/clipboard.rs:56-79) as the payload:
//    `id` (not `record_id`), string `payload`, `blob_storage_key`, `pinned`,
//    `expires_at`, `type` in Rust snake_case (incl. `web_url`), and NO
//    `source_app`. `BroadcastClipPayload` requires `record_id`, `source_app` and
//    an object `payload`, so a raw record would throw on every live push.
//  * ACK **inbound** — `bridge.rs:267,271` answer PIN/DELETE with `{accepted}`
//    only (no `server_ts`, which `AckPayload` requires), and `bridge.rs:207`
//    serialises a push rejection as Rust's `{:?}` of the single `RejectCode`
//    variant — the literal `"QuotaExceeded"` (`service/src/sync.rs:79-82`) —
//    while contract §5.2 says `QUOTA_EXCEEDED`.
//
// Adapting here (rather than in the models) keeps `PushClipUseCase`,
// `CursorReplay`, `Heartbeat` and `OfflineQueue` — which speak the contract —
// working unchanged against the gateway. Everything else is passed through
// byte-stable in contract field order.
//
// Two deliberate, documented losses:
//   * `pinned` / `expires_at` on a live BROADCAST_CLIP have no slot in the
//     contract payload model and are dropped; the same fields DO survive on the
//     SYNC_BATCH path, whose records stay opaque maps.
//   * `web_url` has no `ClipType` value (contract §2.4 ships four variants), so
//     it degrades to `text` — mirroring the hub's own lossy `parse_clip_type`
//     direction (`bridge.rs:359-367`).
//
// This file is pure Dart (zero host-framework dependency).
library qcopy_sync.data.transport.lan_wire_codec;

import 'dart:convert';

import '../codec/json_message_codec.dart';
import '../codec/message_codec.dart';
import '../models/messages/clip_body.dart';
import '../models/messages/message_envelope.dart';
import '../models/messages/message_type.dart';

/// Gateway payload keys read by `bridge.rs:170-191`.
const String lanKeyType = 'type';
const String lanKeyPayload = 'payload';
const String lanKeyDataB64 = 'data_b64';
const String lanKeyMime = 'mime';
const String lanKeyClientTs = 'client_ts';
const String lanKeyFilename = 'filename';
const String lanKeySize = 'size';
const String lanKeyStorageKey = 'storage_key';

/// [MessageCodec] that reads and writes the gateway dialect.
///
/// Drop-in for [JsonMessageCodec]: the proto guard (§1.2) and envelope dispatch
/// are delegated to it after shape normalisation.
class LanWireCodec extends MessageCodec {
  /// Creates the adapter.
  const LanWireCodec();

  static const JsonMessageCodec _base = JsonMessageCodec();

  @override
  String encode(MessageEnvelope msg) {
    final payload = msg.payload.toJson();
    final wirePayload = msg.type == MessageType.pushClip
        ? flattenPushClipPayload(payload)
        : payload;
    return jsonEncode(<String, dynamic>{
      'proto': msg.proto,
      'type': msg.type.wireName,
      'msg_id': msg.msgId,
      'ts': msg.ts,
      'payload': wirePayload,
    });
  }

  @override
  MessageEnvelope decode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      throw const FormatException('Message is not valid JSON');
    }
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Message must be a JSON object');
    }
    return _base.decode(jsonEncode(normalizeInboundEnvelope(decoded)));
  }
}

/// Rewrites a contract PUSH_CLIP payload into the gateway's flat dialect.
///
/// Only the keys the hub actually reads are emitted, plus `filename` / `size` /
/// `storage_key`, which the hub ignores today (`bridge.rs:182-191`) but the
/// mini program already sends — sending them is harmless and forward-compatible.
/// `source_device`, `source_app` and `dedup_hash` are dropped on purpose: the
/// hub stamps `source_device` from the authenticated session and recomputes
/// `dedup_hash` itself (`sync.rs:257`).
Map<String, dynamic> flattenPushClipPayload(Map<String, dynamic> payload) {
  final out = <String, dynamic>{};
  final type = payload['type'];
  if (type is String) out[lanKeyType] = type;
  if (payload.containsKey(lanKeyClientTs)) {
    out[lanKeyClientTs] = payload[lanKeyClientTs];
  }

  final body = payload[lanKeyPayload];
  if (body is Map<String, dynamic>) {
    final text = body['text'];
    if (text is String) out[lanKeyPayload] = text;

    // Inline blob bytes: `data_b64` first (file_small), else the image
    // thumbnail — the gateway has one blob slot (`data_b64`).
    final blob = body['data_b64'] ?? body['thumbnail_b64'];
    if (blob is String) out[lanKeyDataB64] = blob;

    for (final entry in <String, String>{
      'mime': lanKeyMime,
      'filename': lanKeyFilename,
      'size': lanKeySize,
      'storage_key': lanKeyStorageKey,
    }.entries) {
      final value = body[entry.key];
      if (value != null) out[entry.value] = value;
    }
  } else if (body is String) {
    // Already flat (a caller that bypassed the model): keep it as-is.
    out[lanKeyPayload] = body;
  }
  return out;
}

/// Translates gateway payload shapes into the contract shapes the models expect.
///
/// Returns a NEW envelope map; the input is never mutated.
Map<String, dynamic> normalizeInboundEnvelope(Map<String, dynamic> envelope) {
  final type = envelope['type'];
  final payload = envelope['payload'];
  if (payload is! Map<String, dynamic>) return envelope;

  if (type == 'BROADCAST_CLIP') {
    final normalized = _broadcastFromRecord(payload);
    if (normalized == null) return envelope;
    return <String, dynamic>{...envelope, lanKeyPayload: normalized};
  }

  if (type == 'ACK') {
    return <String, dynamic>{...envelope, lanKeyPayload: _normalizeAck(payload)};
  }

  return envelope;
}

/// Maps a hub `ClipboardRecord` payload onto the contract BROADCAST_CLIP shape.
///
/// Returns null when the payload is not record-shaped (i.e. it already carries
/// `record_id`), so a contract-shaped broadcast passes through untouched.
Map<String, dynamic>? _broadcastFromRecord(Map<String, dynamic> payload) {
  if (payload.containsKey('record_id')) return null;
  final id = payload['id'];
  if (id is! String) return null;

  final wireType = _clipTypeWire(payload[lanKeyType]);
  final body = <String, dynamic>{};
  final inline = payload[lanKeyPayload];
  if (inline is String) {
    // One string column, two dialects: UTF-8 for text/url records and BASE64
    // for the inline image / file_small ones (`clipboard.rs:26`). Only the
    // first is the body's text — mislabelling a picture as text is what made
    // every received image render as a bare file row.
    body[wireType == ClipType.text.wireName ? 'text' : 'thumbnail_b64'] =
        inline;
  }
  // The record carries these flat; the body wants them nested. Dropping them
  // left every received file clip nameless ('file', no size, no kind).
  for (final key in const [lanKeyFilename, lanKeyMime, lanKeySize]) {
    if (payload[key] != null) body[key] = payload[key];
  }
  final blobKey = payload['blob_storage_key'] ?? payload[lanKeyStorageKey];
  if (blobKey is String) body[lanKeyStorageKey] = blobKey;

  return <String, dynamic>{
    lanKeyType: wireType,
    lanKeyPayload: body,
    'source_device': payload['source_device'] as String? ?? '',
    // Not carried on the gateway: the hub identifies the origin by
    // `source_device` only. Empty keeps the required, non-null model field.
    'source_app': '',
    'client_ts': payload['client_ts'] as int? ?? 0,
    'server_ts': payload['server_ts'] as int? ?? 0,
    'record_id': id,
    if (payload['dedup_hash'] is String) 'dedup_hash': payload['dedup_hash'],
  };
}

/// `web_url` (and anything the four-variant contract enum cannot express)
/// degrades to `text`; everything already contract-shaped is left alone.
String _clipTypeWire(Object? wire) {
  switch (wire) {
    case 'image':
      return ClipType.image.wireName;
    case 'file_small':
      return ClipType.fileSmall.wireName;
    case 'file_large':
      return ClipType.fileLarge.wireName;
    case 'web_url':
    case 'weburl':
    default:
      return ClipType.text.wireName;
  }
}

Map<String, dynamic> _normalizeAck(Map<String, dynamic> payload) {
  final out = <String, dynamic>{...payload};

  // PIN / DELETE ACKs carry no server_ts (bridge.rs:267,271). AckPayload
  // requires one; 0 means "this ack is not a clock authority" — consumers must
  // not advance a cursor from it. PUSH ACKs always carry the real server_ts.
  out.putIfAbsent('server_ts', () => 0);

  final code = out['code'];
  if (code is String && code.isNotEmpty) {
    out['code'] = _toContractCode(code);
  }
  return out;
}

/// `QuotaExceeded` (Rust `{:?}` of the enum variant) → `QUOTA_EXCEEDED`
/// (contract §5.2), leaving values that are already normalised untouched.
String _toContractCode(String code) {
  final snake = code.replaceAllMapped(
    RegExp(r'([a-z0-9])([A-Z])'),
    (m) => '${m.group(1)}_${m.group(2)}',
  );
  return snake.toUpperCase();
}
