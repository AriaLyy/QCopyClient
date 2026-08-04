/// qcopy_sync barrel export.
///
/// Apps and packages MUST import only this file:
///   import 'package:qcopy_sync/qcopy_sync.dart';
library qcopy_sync;

// T-02: protocol codec + WS message models (contract v1.1 §1.2/§2.1/§2.3/§2.4).
export 'data/codec/json_message_codec.dart';
export 'data/codec/message_codec.dart';
export 'data/models/messages/ack_payload.dart';
export 'data/models/messages/auth_payloads.dart';
export 'data/models/messages/broadcast_clip_payload.dart';
export 'data/models/messages/clip_body.dart';
export 'data/models/messages/control_payloads.dart';
export 'data/models/messages/error_payload.dart';
export 'data/models/messages/file_payloads.dart';
export 'data/models/messages/message_envelope.dart';
export 'data/models/messages/message_payload.dart';
export 'data/models/messages/message_type.dart';
export 'data/models/messages/push_clip_payload.dart';
export 'data/models/messages/sync_payloads.dart';

// T-03 (T-F05): SHA-256 streaming hash + content addressing.
export 'data/sync/sha256_hasher.dart' show Sha256Hasher;
