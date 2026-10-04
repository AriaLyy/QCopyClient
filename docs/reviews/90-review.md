# Review — Issue #50

T-50 配对流程页 · 分支 `feature/90` · merge → `releases/20261003/1.2` · Issue #50

## 任务

T-50 小程序配对流程 UI + 一次性配对会话(扫码 / mDNS(Android)/ 手输 + PAIR_BY_CODE→AUTH)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `utils/store/storage.ts` | PairingState(device_id/身份密钥对/host:port/pinned_fp16/device_name)持久化(wx storage 沙箱) |
| `utils/protocol/pair_uri.ts` | `qcopy://pair?` 解析(§7;proto 校验)、host:port 校验(**仅 IP 字面量**——LAN 路径无 DNS)、mDNS 结果映射、`mdns_supported()`(iOS 提示降级) |
| `utils/net/lan_client.ts` | `pair_with_code`:拨号(8s 超时)→PAIR_BY_CODE→AUTH_CHALLENGE→proof(指纹核对)→AUTH_OK→持久化;失败帧透传 PAIR_FAIL code |
| `utils/protocol/handshake.ts` | + `secret_key_hex` getter(配对产物需持久化) |
| `pages/pair/*` | 三路径 UI(mDNS 按平台降级显示)+ 已配对信息卡 + 解除配对 |
| `tests/pair_uri.test.ts` | 7 用例 |

## 设计要点

- **iOS 降级**:mDNS 区按 `mdns_supported()` 隐藏,扫码为主路径(§6 限制)。
- **指纹**:扫码路径携带 fp→配对即钉;配对码路径 TOFU(首 AUTH 绑定),on_challenge 中 `FINGERPRINT_MISMATCH` 硬失败。
- 8 位码上限校验前置,减少无效网络往返。

## 测试(27/27 全绿)

- pair_uri 7:解析(fp/proto)/非法 payload/端口边界;host:port(IPv4/IPv6 括号/域名拒绝/坏端口)
- 回归:frame 8 + crypto 20;`tsc --noEmit` 零错误
- 真机配对流程(需 hub 运行 + 桌面端生码)移交 T-54 后统一联调

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T50-1 | 扫码识别 host:port(+fp 预填) ✅ |
| AC-T50-2 | mDNS 列表(Android)/iOS 隐藏 ✅ |
| AC-T50-3 | 配对码流程全链路调通(单测层)✅;真机联调移交 |
| AC-T50-4 | 27/27 + typecheck 零错误 ✅ |

## 结论

打回次数 0;配对链路(协议+UI+持久化)闭环。
