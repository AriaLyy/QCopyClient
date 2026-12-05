// Canonical hub-side JSON fixtures (contract v1.1) used as the independent
// source of truth for the cross-stack codec roundtrip (AC-T02-4).
//
// Every fixture is authored strictly in the contract field order:
//   envelope:  proto, type, msg_id, ts, payload   (§2.1)
//   payloads:  per §2.3 / §2.4 / §2.5 field order
//
// The Rust hub (中枢) will emit/consume this exact wire shape; the Flutter
// codec must reproduce it byte-for-byte after decode -> encode.
library;

/// Map of fixture name -> canonical wire JSON string.
const Map<String, String> contractFixtures = <String, String>{
  // --- AUTH family (§2.3 / §3.1) ---
  'AUTH': '{"proto":"v1","type":"AUTH","msg_id":"11111111-1111-4111-8111-111111111111","ts":1690000000000,"payload":{"device_id":"dev-01","client_challenge":"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"}}',
  'AUTH_CHALLENGE': '{"proto":"v1","type":"AUTH_CHALLENGE","msg_id":"22222222-2222-4222-8222-222222222222","ts":1690000000001,"payload":{"server_challenge":"fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210","server_cert_pem":"-----BEGIN CERTIFICATE-----\\nMIIB\\n-----END CERTIFICATE-----","ts":1690000000001,"nonce":"abcdef0123456789abcdef0123456789"}}',
  'AUTH_PROOF': '{"proto":"v1","type":"AUTH_PROOF","msg_id":"33333333-3333-4333-8333-333333333333","ts":1690000000002,"payload":{"signature":"c2lnbmF0dXJlLWJhc2U2NA=="}}',
  'AUTH_OK': '{"proto":"v1","type":"AUTH_OK","msg_id":"44444444-4444-4444-8444-444444444444","ts":1690000000003,"payload":{"device_id":"dev-01","server_ts":1690000000003}}',
  'AUTH_FAIL': '{"proto":"v1","type":"AUTH_FAIL","msg_id":"55555555-5555-4555-8555-555555555555","ts":1690000000004,"payload":{"code":"SIG_INVALID","reason":"signature mismatch"}}',

  // --- PUSH_CLIP four variants (§2.4) ---
  'PUSH_CLIP_text': '{"proto":"v1","type":"PUSH_CLIP","msg_id":"66666666-6666-4666-8666-666666666666","ts":1690000000005,"payload":{"type":"text","payload":{"text":"hello"},"source_device":"dev-01","source_app":"com.qcopy.desktop","client_ts":1690000000005,"dedup_hash":"dddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddddd"}}',
  'PUSH_CLIP_image': '{"proto":"v1","type":"PUSH_CLIP","msg_id":"77777777-7777-4777-8777-777777777777","ts":1690000000006,"payload":{"type":"image","payload":{"thumbnail_b64":"dGh1bWI=","full_storage_key":"kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk","width":1920,"height":1080},"source_device":"dev-01","source_app":"com.qcopy.desktop","client_ts":1690000000006}}',
  'PUSH_CLIP_file_small': '{"proto":"v1","type":"PUSH_CLIP","msg_id":"88888888-8888-4888-8888-888888888888","ts":1690000000007,"payload":{"type":"file_small","payload":{"filename":"report.pdf","mime":"application/pdf","size":524288,"data_b64":"ZGF0YQ=="},"source_device":"dev-01","source_app":"com.qcopy.desktop","client_ts":1690000000007}}',
  'PUSH_CLIP_file_large': '{"proto":"v1","type":"PUSH_CLIP","msg_id":"99999999-9999-4999-8999-999999999999","ts":1690000000008,"payload":{"type":"file_large","payload":{"filename":"big.mov","mime":"video/quicktime","size":10485760,"storage_key":"mmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmmm"},"source_device":"dev-01","source_app":"com.qcopy.desktop","client_ts":1690000000008}}',

  // --- ACK (§2.5) ---
  'ACK_accepted': '{"proto":"v1","type":"ACK","msg_id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa","ts":1690000000009,"payload":{"server_ts":1690000000009,"storage_key":"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee","accepted":true}}',
  'ACK_dup': '{"proto":"v1","type":"ACK","msg_id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb","ts":1690000000010,"payload":{"server_ts":1690000000009,"accepted":false,"code":"DUP_PUSH"}}',

  // --- BROADCAST_CLIP (§2.3: PUSH_CLIP payload + server_ts + record_id; `pinned` since the favorites addendum §4.5) ---
  'BROADCAST_CLIP': '{"proto":"v1","type":"BROADCAST_CLIP","msg_id":"cccccccc-cccc-4ccc-8ccc-cccccccccccc","ts":1690000000011,"payload":{"type":"text","payload":{"text":"broadcast"},"source_device":"dev-02","source_app":"com.qcopy.desktop","client_ts":1690000000011,"server_ts":1690000000012,"record_id":"rec-01","pinned":false}}',

  // --- SYNC / SYNC_BATCH (§2.3) ---
  'SYNC': '{"proto":"v1","type":"SYNC","msg_id":"dddddddd-dddd-4ddd-8ddd-dddddddddddd","ts":1690000000012,"payload":{"last_cursor":1690000000000,"limit":100}}',
  'SYNC_BATCH': '{"proto":"v1","type":"SYNC_BATCH","msg_id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee","ts":1690000000013,"payload":{"records":[{"record_id":"rec-01","server_ts":1690000000010}],"has_more":false,"next_cursor":1690000000010}}',

  // --- DOWNLOAD_FILE / FILE_CHUNK (§2.3) ---
  'DOWNLOAD_FILE': '{"proto":"v1","type":"DOWNLOAD_FILE","msg_id":"ffffffff-ffff-4fff-8fff-ffffffffffff","ts":1690000000014,"payload":{"storage_key":"ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff","range":{"start":0,"end":1023}}}',
  'FILE_CHUNK': '{"proto":"v1","type":"FILE_CHUNK","msg_id":"11111111-2222-4333-8444-555555555555","ts":1690000000015,"payload":{"storage_key":"gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg","seq":1,"total_seq":3,"data_base64":"Y2h1bmsx","eof":false}}',

  // --- PIN / DELETE / broadcasts (§2.3) ---
  'PIN': '{"proto":"v1","type":"PIN","msg_id":"22222222-3333-4444-8555-666666666666","ts":1690000000016,"payload":{"record_id":"rec-01","pinned":true}}',
  'DELETE': '{"proto":"v1","type":"DELETE","msg_id":"33333333-4444-4555-8666-777777777777","ts":1690000000017,"payload":{"record_id":"rec-01"}}',
  'BROADCAST_PIN': '{"proto":"v1","type":"BROADCAST_PIN","msg_id":"44444444-5555-4666-8777-888888888888","ts":1690000000018,"payload":{"record_id":"rec-01","server_ts":1690000000018,"by_device":"dev-03"}}',
  'BROADCAST_DELETE': '{"proto":"v1","type":"BROADCAST_DELETE","msg_id":"55555555-6666-4777-8888-999999999999","ts":1690000000019,"payload":{"record_id":"rec-02","server_ts":1690000000019,"by_device":"dev-03"}}',

  // --- PING / PONG / KICKED / ERROR (§2.3) ---
  'PING': '{"proto":"v1","type":"PING","msg_id":"66666666-7777-4888-8999-aaaaaaaaaaaa","ts":1690000000020,"payload":{}}',
  'PONG': '{"proto":"v1","type":"PONG","msg_id":"77777777-8888-4999-8aaa-bbbbbbbbbbbb","ts":1690000000021,"payload":{}}',
  'KICKED': '{"proto":"v1","type":"KICKED","msg_id":"88888888-9999-4aaa-8bbb-cccccccccccc","ts":1690000000022,"payload":{"reason":"revoked"}}',
  'ERROR': '{"proto":"v1","type":"ERROR","msg_id":"99999999-aaaa-4bbb-8ccc-dddddddddddd","ts":1690000000023,"payload":{"code":"CURSOR_OUT_OF_TTL","reason":"cursor too old","fatal":false}}',
  'ERROR_fatal': '{"proto":"v1","type":"ERROR","msg_id":"aaaaaaaa-bbbb-4ccc-8ddd-eeeeeeeeeeee","ts":1690000000024,"payload":{"code":"MSG_TOO_LARGE","reason":"frame too large","fatal":true}}',

  // --- FAVORITES_QUERY / FAVORITES_SNAPSHOT (protocol addendum "favorites" §4.7 / §4.8) ---
  // The snapshot answers the query, so it echoes the query's ts (addendum §1).
  'FAVORITES_QUERY': '{"proto":"v1","type":"FAVORITES_QUERY","msg_id":"bbbbbbbb-7777-4888-8999-bbbbbbbbbbbb","ts":1690000000025,"payload":{"keys":["0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"],"deleted_since":1690000000019}}',
  'FAVORITES_SNAPSHOT': '{"proto":"v1","type":"FAVORITES_SNAPSHOT","msg_id":"cccccccc-8888-4999-8aaa-cccccccccccc","ts":1690000000025,"payload":{"pinned":["0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef"],"missing":["fedcba9876543210fedcba9876543210fedcba9876543210fedcba9876543210"],"deleted":[{"record_id":"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","deleted_at":1690000000019}],"deleted_cursor":1690000000019}}',
};
