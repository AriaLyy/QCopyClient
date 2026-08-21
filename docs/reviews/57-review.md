# Review Report — T-34 (#57)

- **PR**: #67 `[T-34] MobileBroadcastService：接收管线 + 防回环 + 汇总通知 + 降级横幅 (#57)`
- **分支**: feature/57 → releases/20260818/1.1（squash）
- **merge_commit**: `29574913e4ff9f02c682a2aaf9e2767fca2eb016`
- **engineer_commit**: `a800595`（sync-merge 6426cbc 已含，无冲突）
- **日期**: 2026-08-21 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 157/157 独立复跑全绿；逐组 AC-T34-1..5 = 7+4+4+8+4；异常 8 类全落测（写入失败/权限拒绝/防回环/汇总边界 0-N-跨窗口/大文本截断 48 字符/通知调用失败/畸形 SYNC_BATCH/权限通道崩溃） |
| B | PRD 完善度 | 9/10 | PM 决议①③、BR-T02 防回环、A-ARCH-4 image 不写剪贴板、A11 可调阈值、A12 降级横幅全交付；通知 action 按钮以整通知点击深链合理替代并明确移交 |
| C | 技术方案一致 | 9/10 | 分层 services/di/presentation widgets 正确；仅消费 T-26/27/28 交付面不改实现；公开面最小 start/stop/outcomes；`dedupGuardProvider` 一行最小接线（sync_providers.dart:88/:99）兑现 T-30 遗留建议、session 实现零改动 |
| D | 打回次数 | 10/10 | 首次评审通过（429 中断为外部事件） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 157/157 All tests passed（基线 107 + 新增 50） |
| 逐 AC 复跑 | AC-T34-1: 7/7 · AC-T34-2: 4/4 · AC-T34-3: 4/4 · AC-T34-4: 8/8 · AC-T34-5: 4/4 |
| diff 范围 | 18 文件 +2733/−11（6426cbc merge-base） |
| 共享 guard 接线 | `dedupGuardProvider` sync_providers.dart:88 定义、:99 注入 session ✅ |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## AC 验收（Issue #57）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 5 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T34-1 | ✅ | 7/7：text 写剪贴板+前台 Toast/后台静默；image 仅 Toast（A-ARCH-4） |
| AC-T34-2 | ✅ | 4/4：file 通知；file_large 零下载；storageKey 深链 |
| AC-T34-3 | ✅ | 4/4：同 sha256 完全静默；共享 guard 双向贯通 |
| AC-T34-4 | ✅ | 8/8：SYNC_BATCH 汇总；阈值可配置 |
| AC-T34-5 | ✅ | 4/4：权限拒绝降级横幅 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #57）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. 通知 [下载]/[查看] action 按钮：T-27 notifyFile 无 action 面，当前整通知点击深链替代；按钮级需扩展 T-27 面或 T-35 自绘
2. 条目级定位依赖 T-31 助手列表（storageKey 匹配）；file_small 落盘在 T-31/T-35
3. [去开启] 现调 requestPermission()；系统设置页跳转需 app_settings 插件（T-36/T-37 决策）
4. 服务常驻启动依赖 T-32/T-36 session 配置（placeholder AsyncError 降级，T-28 同款约定）
5. A11 阈值默认 2（可配置常量）；如需默认 3 只改一处
6. 通知渠道名中文本地化（T-27 既有遗留合并跟踪）

## 结论

**T-34 交付合格。批次 4 剩 T-32(#53) 收尾、T-29(#54) 待 PR；T-31(#59) 依赖 T-29。**
