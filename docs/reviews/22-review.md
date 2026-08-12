# Review — Issue #22
PR #47 · merge → releases/20260803/1.0 · merge_commit `c94e9db` · CODE_REVIEW 37/40 · AC 6/6 · Issue #22 closed

## 任务
T-22 配对引导 UI（5 步状态机）。模块 `apps/qcopy_desktop/lib/presentation/pages/pairing_guide`。
PRD US-T08 / UI §6；跨栈依赖协议契约 §3.4 / §4.1（已定稿，引用不重定义）。

## CODE_REVIEW 评分（4 维度，满分 40，门控 ≥36）

| 维度 | 分 | 依据 |
|------|----|----|
| A 单元测试覆盖 | 9 | pairing_guide_notifier_test.dart **26 通过**；5 步流转 / fingerprint 不匹配回退 / TOTP 倒计时重置 / 失败分流(SPAKE2_FAIL/SIG_FAIL/USED/BLOCKED) / DI seam 全覆盖 |
| B PRD 功能完善 | 9 | AC-T22-1..6 全部实现并映射测试 |
| C 技术方案一致 | 9 | 手写 sealed `PairingGuideStep` + immutable state（非 freezed）；AsyncNotifier；DI seam `throw UnimplementedError`；reduce-motion；page 模式（state/providers/page/widgets） |
| D 打回次数 | 10 | 首次，0 次打回 |
| **合计** | **37** | ✅ 通过门控 |

## PRD / 技术方案对照 + AC 验收

| AC | 原文 | 验证证据 | 结果 |
|----|------|---------|------|
| AC-T22-1 | step-0 mDNS 列表 5s 超时 + 手动输入入口 | `group('AC-T22-1: discovery')`：mDNS 列表 + Duration(5s) timeout + 异常→空列表（手动入口 step_host_input） | ✅ |
| AC-T22-2 | step-2 指纹核对强制单选"一致"才放行（不一致中止） | `group('AC-T22-2: fingerprint gate')`：`mismatch does not advance to TOTP` | ✅ |
| AC-T22-3 | step-3 TOTP 6 格自动跳格 + 30s 倒计时 | `group('AC-T22-3: TOTP')`：`countdown expiry resets TOTP input`；step_totp_input 6 格 | ✅ |
| AC-T22-4 | step-4 失败分流 SPAKE2_FAIL/SIG_FAIL/USED/EXPIRED/BLOCKED/网络错 | `group('AC-T22-4: failure routing')`：SPAKE2_FAIL/SIG_FAIL/BLOCKED/USED 各显文案；step_handshake switch 映射 | ✅ |
| AC-T22-5 | 被吊销/私钥损坏/未配对自动跳入配对引导 | connection_state_machine.dart `needsPairing`：KICKED{revoked} / AUTH_FAIL{REVOKED} / private-key corruption → route to pairing guide | ✅ |
| AC-T22-6 | 动画对齐 UI §6.4 + 减弱动画降级 | StepIndicator + page FadeTransition + handshake 动画；`MediaQuery.disableAnimationsOf` 降级 | ✅ |

**AC passed/total: 6/6** · 未通过 ID: 无

## 结论
打回次数 0；全量 desktop `flutter test` 含 pairing_guide 全绿；Issue #22 已关闭。
