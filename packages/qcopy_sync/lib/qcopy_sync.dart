/// qcopy_sync barrel export.
library qcopy_sync;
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
export 'data/sync/sha256_hasher.dart' show Sha256Hasher;
export 'platform/clipboard_interface.dart';
export 'platform/keystore_interface.dart';
export 'domain/repositories/keystore_repository.dart';
export 'platform/mdns_interface.dart';
export 'data/models/qr_payload.dart';
export 'domain/entities/discovered_server.dart';
export 'domain/repositories/discovery_repository.dart';
export 'data/datasources/local_store.dart';
export 'data/auth/ed25519_signer.dart';
export 'data/auth/auth_handshaker.dart';
export 'data/auth/rest_signer.dart';
export 'data/datasources/fingerprint_store.dart';
export 'data/transport/transport.dart';
export 'data/transport/frame_guard.dart';
export 'data/transport/web_socket_transport.dart';
export 'data/transport/lan_frame_codec.dart';
export 'data/transport/lan_gateway_transport.dart';
export 'data/transport/lan_session_crypto.dart';
export 'data/transport/lan_wire_codec.dart';
export 'data/connection/reconnect_backoff.dart';
export 'data/connection/heartbeat.dart';
export 'data/connection/connection_state_machine.dart';

// T-10 (T-F06): dedup guard.
export 'data/sync/dedup_guard.dart';

// T-09 (T-F04): LWW merge + cursor replay.
export 'data/sync/lww_merger.dart';
export 'data/sync/cursor_replay.dart';

export 'domain/usecases/push_clip.dart';
export 'data/sync/offline_queue.dart';

// T-12 (T-F07): file-transfer HTTP abstraction + DTOs. Exposed so that the
// FileUploader/FileDownloader unit tests can implement fakes against the
// FileHttpTransfer seam (DIP). The Dio concretion (dio_file_http_transfer.dart)
// is intentionally NOT re-exported — it is an infra detail.
export 'data/filetransfer/file_http_transfer.dart';
export 'data/filetransfer/file_router.dart';
export 'data/filetransfer/file_uploader.dart';
export 'data/filetransfer/file_downloader.dart';

export 'data/pairing/spake2_pairing.dart';
export 'data/pairing/dart_spake2_client.dart';
export 'data/pairing/http_pairing_transport.dart';
export 'domain/crypto/spake2_ed25519.dart';
export 'data/pairing/lan_pairing_client.dart';
export 'data/pairing/totp_generator.dart';
export 'domain/usecases/pair_device.dart';
export 'data/filetransfer/file_transfer_exceptions.dart';
export 'platform/tray_interface.dart';
export 'platform/notification_interface.dart';
export 'presentation/states/connection_status.dart';
export 'presentation/providers/connection_provider.dart';
export 'platform/hotkey_interface.dart';
