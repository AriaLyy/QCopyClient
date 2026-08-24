# Review Report — T-32 (#53)

- **PR**: #69 `[T-32] 配对引导移动版：扫码主路径 + 指纹回显 + 手输 fallback + 失败分流 + /revoked (#53)`
- **分支**: feature/53 → releases/20260818/1.1（squash）
- **merge_commit**: `6d2c3a6b7079e5725ae87fe32d1dfb3ca9ba02a7`
- **engineer_commits**: `786daf3`（实现，30 文件 +5900/−153，71 新测试）→ `e3b862b`（sync-merge 8b9a7bd）→ `6a2bbf4`（合并去重修复，消除 ambiguous_import）→ `1a17afc`（二次 sync-merge 47bed0c）
- **日期**: 2026-08-24 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 315/315 独立复跑全绿（合并树全量）；逐组 AC-T32-1..7 = 7+4+4+8+8+3+3；异常全落测（非 QCopy 码停留、ttl 失效、指纹不符+安全事件、TOTP 时钟注入、host:port 校验矩阵、七类失败分流含 BLOCKED 倒计时禁用、PopScope 拦截） |
| B | PRD 完善度 | 9/10 | US-T05 配对全链路交付：扫码主路径/指纹回显一键确认/TOTP 本地自动/跨网手输 fallback/七类失败分流//revoked/信任三件持久化/needsPairing 门；§5.7 动画部分实现（明示移交） |
| C | 技术方案一致 | 9/10 | Clean Architecture 落位（presentation 页面四件套 + widgets / domain usecase / data platform / di 接线）；T-28 文件按占位注释指引组合真实 provider（实现零改动）；ARB zh 189 键 = en 189 键；内核/desktop 零改动；CS-1 落实（hello `pairing_id=''` + TODO×2） |
| D | 打回次数 | 10/10 | 首次评审通过（两次 sync-merge 为 PR 就绪流程步骤，非质量打回） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑，合并树） | 315/315 All tests passed |
| 逐 AC 复跑 | AC-T32-1: 7/7 · -2: 4/4 · -3: 4/4 · -4: 8/8 · -5: 8/8 · -6: 3/3 · -7: 3/3 |
| commit 血统 | `git merge-base --is-ancestor 1a17afc HEAD` → true（4 commit 链全在） |
| ARB parity | python3 json：zh 189 = en 189 键集相等 |
| 结构 grep | `PopScope(canPop:false)` revoked_page.dart:41；`fingerprintStoreProvider` 真实组合 sync_providers.dart:63/:92；`pairingId` 预留 pair_via_qr.dart:186/:210；`TODO(CS-1)`×2 |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## sync-merge 冲突解决记录（两次）

1. **e3b862b（sync-merge 8b9a7bd，T-27/28/34 squash 落地后）**：l10n ARB 键并集 + gen-l10n 重新生成；di/platform_providers.dart 接线并集；合并树暴露 ambiguous_import → **6a2bbf4** 修复（l10n generated 重复导出去重）。
2. **1a17afc（sync-merge 47bed0c，T-29 squash 41ac914 落地后）**：`git merge-base --is-ancestor 41ac914 HEAD` 诊断 MERGEABLE=False 成因；实际冲突 4 文件（ARB 键并集 94 键/locale + gen-l10n 再生成）；「剩余占位」测试被 T-29 版本取代，全量 316→315（并集去重，无断言削弱）。

## AC 验收（Issue #53）

**AC 7/7 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 7 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T32-1 | ✅ | 7/7 qcopy://pair 解析 + proto=v1/ttl 校验；非 QCopy 码停留；3s 去抖+触觉 |
| AC-T32-2 | ✅ | 4/4 指纹 2×8 hex 等宽可复制；不符危险对话框+安全事件 |
| AC-T32-3 | ✅ | 4/4 QR totp_secret 本地自动提交；SPAKE2+ed25519 |
| AC-T32-4 | ✅ | 8/8 host:port 校验矩阵 + 6 格 TOTP + 30s 倒计时 |
| AC-T32-5 | ✅ | 8/8 七类失败分流；BLOCKED 倒计时禁用 |
| AC-T32-6 | ✅ | 3/3 needsPairing 门；/revoked PopScope 拦截 |
| AC-T32-7 | ✅ | 3/3 指纹/密钥对/device_id 三件持久化 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #53）。

## 打回记录

无（首次通过；两次 sync-merge 属 PR 就绪流程）。

## 遗留与移交（12 项）

1. BLOCKED `blockedSeconds` 硬编码 300s（协议无 Retry-After）——TODO(protocol)，下迭代协议演进
2. 安全事件内存 sink（无持久审计）——与桌面同构，待统一审计通道
3. 真机扫码（预览/手电筒）归 T-37；相机控制器逐页释放需 seam 级 dispose 复核
4. PairingService HTTP/SPAKE2-FFI transport 跨栈未合 → `pairingServiceProvider` 保留 override 点，页面测试注入 fake；真 transport 落地时切换
5. QR 缺 totp_secret 静默 no-op——待 UX 决策（建议 T-37 真机阶段定夺）
6. 系统设置深链需 permission_handler（未含，T-36/T-37 决策）
7. §5.7 动画部分实现：扫描线 + reduce-motion 回退有；成功弹性/失败抖动为静态图标
8. 回滚注意：revert 本 squash 后 sync_providers 恢复 T-28 占位版本，T-36 启动接线时需重做（占位注释有指引）
9. needsPairing 复合门（内核状态 || deviceId==null）——真机与 desktop 语义一致性归 T-37 复核
10. CS-1 已落实（hello `pairing_id=''` 中枢解析最近活跃会话）——hub 侧行为待跨栈联调验证
11. 手输路径 `PairingMobileState.pairingId` 预留字段 + `TODO(CS-1)`×2——hub 回显 pairing_id 后接线
12. 全量测试 316→315：sync-merge 并集去重（「剩余占位」测试被 T-29 版本取代），非断言削弱——已核验

## 结论

**T-32 交付合格。批次 4 全部收官（T-27/28/29/30/32/34 已合并关闭）；T-31(#59) 续作中；T-33(#56)/T-36(#58) 已解锁待调度；余 T-35(#60)、T-37(#61)。**
