# Review Report — T-30 (#55)

- **PR**: #66 `[T-30] 即读生命周期：resumed 即读 + sha256 去重 PUSH + staggered 提示数据面 (#55)`
- **分支**: feature/55 → releases/20260818/1.1（squash）
- **merge_commit**: `86039f40346369bb2c524338488da9e50ab181c4`
- **engineer_commit**: `3d54d2b`（sync-merge 6426cbc 已含，无冲突）
- **日期**: 2026-08-20 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 142/142 独立复跑全绿；逐组 AC-T30-1/2/3 = 3+13+7；异常 5 类全落测 + 抖动收敛 + 异常包含（throwing reader contained）+ dispose 后不读 |
| B | PRD 完善度 | 9/10 | US-T04 AC1（resumed 读）/AC2（sha256 去重 PUSH）、BR-T04（后台不读）、A10（无 Toast，数据面交付）全达成；staggered 渲染端按拆分归 T-31 |
| C | 技术方案一致 | 9/10 | 三切片落位 domain/usecases + services + di 与方案 §3/§4 一致；仅依赖 T-26 AndroidClipboard / T-28 MobileSyncSession 接口 + 内核抽象（LocalStore/DedupGuard/Sha256Hasher）；diff 纯新增 6 文件 +1434 |
| D | 打回次数 | 10/10 | 首次评审通过（429 中断为外部事件） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 142/142 All tests passed（基线 107 + 新增 35） |
| 逐 AC 复跑 | AC-T30-1: 3/3 · AC-T30-2: 13/13 · AC-T30-3: 7/7 |
| diff 范围 vs release tip | 6 新文件 +1434：resume_clip_reader.dart(260) / app_lifecycle_observer.dart(98) / instant_read_providers.dart(91) + 三镜像测试(421+236+328) |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## AC 验收（Issue #55）

**AC 3/3 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 3 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T30-1 | ✅ | 3/3：resumed 恰一次 / paused 不读 / inactive-hidden-detached 不读 |
| AC-T30-2 | ✅ | 13/13：同 hash 不发、新 hash 发（dedup_hash 独立 sha256）、空不动、DedupGuard 判重、文本-only、离线入队（真实会话 pendingQueueLength==1） |
| AC-T30-3 | ✅ | 7/7：hint 数据面（item+单调 sequence）+ 无 SnackBar/Toast 断言；渲染端归 T-31 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #55）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. **DedupGuard 未与 MobileSyncSession 共享**：reader 持独立 guard（与 PushClipUseCase 内部标记互不可见），steady-state 由 latest-hash 比对兜底；建议 T-37 集成时引入共享 `dedupGuardProvider` 注入 `syncSessionProvider`（需改 T-28 的 sync_providers.dart，边界外未动）
2. **observer 未接入 app 启动**：依赖 `syncSessionConfigProvider`/`syncLocalStoreProvider` 占位（T-32/T-36 落地后 resolve），接线归 T-37 集成收尾
3. **resumed 时 resync() 未接线**：技术方案 §3/UI §2.3.1 要求回前台 SYNC 增量回放；T-28 已交付 resync() 方法级测试，触发接线与 observer 同点，归 T-37（本 PR 范围按任务定义为剪贴板即读，归属正确）
4. 离线队列极端重复（>10s 窗口再前台）：中枢 DUP_PUSH 按 device_id+client_ts 判重兜底，跨栈联调确认
5. `source_app='qcopy-mobile'` 常量格式与桌面端统一核对（跨栈跟进）

## 结论

**T-30 交付合格。批次 4 剩 T-29(#54)/T-32(#53)/T-34(#57) 进行中；T-31(#59) 依赖 T-29 完成后调度。**
