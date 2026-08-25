# Review Report — T-35 (#60)

- **PR**: #73 `[T-35] 真实下载接入：FileDownloader + 沙盒缓存 + 并发2 + 断点续传 + 状态机 (#60)`
- **分支**: feature/60 → releases/20260818/1.1（squash）
- **merge_commit**: `9be8556c005cc9eb62c4f91b01fc3dec3cadffb0`
- **engineer_commits**: `ef4dd36`（AC-3 沙盒缓存 store）→ `7f10825`（AC-2/4/5 真下载服务）→ `d4e2cdd`（DI 切换 + 失败分流 l10n）→ `70a9b3d`（AC-1 仅触发式下载契约测试）
- **日期**: 2026-08-25 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 433/433 独立复跑全绿；逐组 AC-T35-1..5 = 4+5+10+4+3（组名标签纪律良好，与报告完全一致）；异常全落测（四类失败分流含终态不可重试零调用、续传 Range 头断言、并发排队/同 key/取消三向、缓存命中零网络、生产绑定静默至点击）；WS indeterminate 进度为已知内核限制（明示） |
| B | PRD 完善度 | 9/10 | US-T05 AC2 / US-T07 AC2-4 全交付：仅触发式下载、生命周期四态、A13 沙盒缓存二次点击零下载、失败分流、REST Range 续传；差异化失败文案键已备（UI 消费因页面冻结延后——明示移交） |
| C | 技术方案一致 | 9/10 | 页面红线经 `git diff --name-only` 复核（pages/assistant/ 内仅 assistant_providers.dart 指定 DI 点）；复用内核 FileDownloader/FileHttpTransfer（WS 主/REST 兜底循协议契约 §6）；seam 扩展向后兼容（retry 默认委托 + fake extends 源兼容）；内核/desktop 0 diff；ARB 190=190 |
| D | 打回次数 | 10/10 | 首次评审通过（429 中断一次为外部事件，工作全部落盘存活） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 433/433 All tests passed（release 基线 407 + 新增 26） |
| 逐 AC 复跑 | AC-T35-1: 4/4 · -2: 5/5 · -3: 10/10 · -4: 4/4 · -5: 3/3 |
| commit 血统 | `git merge-base --is-ancestor e861720 HEAD` → true（fast-forward） |
| 范围红线 | `git diff e861720..HEAD -- packages/ apps/qcopy_desktop` → 0 行；page/widgets/item_tile 零触碰 |
| ARB parity | python3 json：zh 190 = en 190 键集相等（+3/locale：损坏提示 + 两类不可重试） |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## AC 验收（Issue #60）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 5 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T35-1 | ✅ | 4/4 零自动下载 + 点击一次；真机打开归 T-37 |
| AC-T35-2 | ✅ | 5/5 生命周期 + 并发 2/同 key 串行/取消 |
| AC-T35-3 | ✅ | 10/10 缓存命中零网络 + store 四方法 |
| AC-T35-4 | ✅ | 4/4 四类失败分流 + 清理断言 |
| AC-T35-5 | ✅ | 3/3 REST 兜底 + Range 续传 + WS 主路径 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #60）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. **T-37 接线三件**：`mobileDownloadDepsProvider` / `mobileDownloadCacheBaseDirProvider`（A13 沙盒目录）/ 生产传输绑定——接线前点击下载 → NETWORK_ERROR（惰性不崩）
2. 3 个失败文案 ARB 键 + `DownloadState.errorCode` 已就绪——差异化 UI 消费落后续 UI 任务（当前通用失败徽标）
3. WS 路径 indeterminate 进度——内核 FileDownloader 无逐 chunk 回调（与 T-29 上传进度同根因，下迭代内核 seam 改进项）
4. WS 取消协作式：内核 future 最长 30s stall 静默丢弃（已防 .part 双写）
5. **跨端语义差异待裁决**：INTEGRITY_FAIL 移动端可重试（任务文本口径）vs 桌面不可重试——T-37/产品复核，对齐只需改一行 `_terminalCodes`
6. file_small 落盘未做（本任务 AC 仅覆盖 file_large；file_small 内容内联无独立缓存语义）——如需另开任务
7. `dedupHash == storage_key` 沿桌面不变式（内容寻址 §4.3.1）——假设接受

## 结论

**T-35 交付合格。12/13 完成关闭；仅剩 T-37 (#61 真机验收清单 + 集成收尾， HITL)。**
