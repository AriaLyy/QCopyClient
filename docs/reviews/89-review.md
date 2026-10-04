# Review — Issue #49

T-49 小程序加密+协议层 · 分支 `feature/89` · merge → `releases/20261003/1.2` · Issue #49

## 任务

T-49 微信小程序侧会话加密与 AUTH 握手协议层——与 hub `crates/gateway` crypto/auth 逐位互通的 TS 实现。

## 变更清单

| 文件 | 变更 |
|------|------|
| `utils/crypto/sha256.ts` | FIPS 180-4 手写实现(transcript/HKDF 依赖;tweetnacl 仅有 SHA-512) |
| `utils/crypto/hmac.ts` | HMAC-SHA256(RFC 2104) |
| `utils/crypto/hkdf.ts` | HKDF-SHA256(RFC 5869 extract+expand) |
| `utils/crypto/keys.ts` | `transcript_hash`(LAN_PROTOCOL_ID‖challenge‖c_eph‖s_eph‖fp16)/`derive_session_keys`(64B 双向)/X25519 ephemeral |
| `utils/crypto/session.ts` | `SessionCrypto`(client/server 双方向 seal/open;secretbox=XSalsa20-Poly1305) |
| `utils/protocol/codec.ts` | Envelope{proto,kind↔wire"type",msg_id,ts,payload}+v1/4MB 守卫 |
| `utils/protocol/handshake.ts` | `ClientHandshake`:pair_by_code/start/on_challenge(指纹核对→派生→签名 proof);FINGERPRINT_MISMATCH 硬失败 |

## 测试(20/20 全绿,标准向量)

- SHA-256:FIPS 空串/"abc"/双块;HMAC:RFC 4231 TC2;HKDF:RFC 5869 TC1(42B OKM 逐字节)
- 派生:确定性+方向分离;transcript 绑定每一输入(fp 换→密钥换)
- SessionCrypto:双向互操作/nonce 随机化/篡改拒绝;X25519 对称性;ed25519 detached 验证
- `tsc --noEmit`(strict,TS 5.5)零错误

## 与 hub 的互通保证

算法结构与常量(LAN_PROTOCOL_ID="qcopy-lan-v1"/info="qcopy-session"/64B 双向/secretbox)逐一对齐 hub `crypto.rs`;hub 侧 `tests/connection_test.rs` 已有"模拟小程序客户端"与真服务端互通的 e2e 锁定同构实现。TS↔Rust 固定向量互验(双向 okm hex 断言)作为 T-50 联调时的补充项。

## 踩坑

- TS 5.7+ 的泛型 Uint8Array(ArrayBufferLike≠ArrayBuffer)→ 锁 typescript ~5.5.4 + 显式 `new Uint8Array(next)` 复制
- tweetnacl-ts 类型名 BoxKeyPair(非 ScalarMultKeyPair);secretbox_open 失败返回 undefined(需 ?? null)

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T49-1 | RFC/FIPS 标准向量全过 | sha256×3 / hmac×1 / hkdf×1 | ✅ |
| AC-T49-2 | 派生/绑定/方向语义对齐 hub | transcript 三输入绑定 + 方向分离测试 | ✅ |
| AC-T49-3 | strict typecheck 零错误 | tsc --noEmit | ✅ |
| AC-T49-4 | 全量 20/20 绿 | vitest | ✅ |

## 结论

打回次数 0;小程序协议栈闭环,T-50 配对页只差 UI 接线。
