# Review Report — T-31 (#59)

- **PR**: #72 `[T-31] 文件助手页：状态机 + 列表交互 + 输入栏 + 连接状态条 + PIN 用例 + 下载 seam (#59)`
- **分支**: feature/59 → releases/20260818/1.1（squash）
- **merge_commit**: `eb924b3528959191852700cb2ddc0f2a77e0b115`
- **engineer_commits**: `8b7cb9a`（l10n 全量文案）→ `26f42f8`（PinItem 用例 M-F09）→ `75d79f0`（MobileDownloadService seam + Fake）→ `90ee23c`（AssistantNotifier 状态机）→ `90b8018`（ConnectionStatusStrip 3 态 + 抽屉 M-F06）→ `c79e045`（页面四件套 + A10 入场）→ 两次 sync-merge（2967309 T-33 后 / `7dba5c5` T-36 后含 0c94ead docs）
- **日期**: 2026-08-25 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 407/407 独立复跑全绿（新增 48）；五类异常全落测（空/无结果、store 故障+重试、PIN 通道失败回退、发送失败/离线排队、状态条三态边界）；扣分：两处组标签错标（strip 组标 AC-T31-2、copy 用例归 AC-T31-3/5 组）致逐 AC 复跑需人工定位——覆盖本身完整 |
| B | PRD 完善度 | 9/10 | 六条 AC 全交付：三类条目渲染/复制脉冲保序/发送管线含 512KB 分流/PIN 分区+chip 联动/状态条+抽屉/搜索筛选+撤销+刷新；「打开」动作与图片复制按计划移交 T-35/后续并明示 |
| C | 技术方案一致 | 9/10 | Clean Architecture（domain usecase/seam ↔ presentation 四件套）；MobileDownloadService 置 domain/seams（模块 glob 轻微偏差，为与 file_picker seam 对齐，明示）；token+l10n 零硬编码；内核/desktop 0 diff；ARB 187=187；**发现并修复实现真 bug**：`AsyncValue.value` 无数据 error 态 rethrow → `valueOrNull` ×10（grep 复核） |
| D | 打回次数 | 10/10 | 首次评审通过（三次 429 中断为外部事件，工作全部落盘存活） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 407/407 All tests passed（release 基线 359 + 新增 48） |
| 逐 AC 复跑 | AC-T31-1: 7/7 · -3: 14/14 · -4: 6/6 · -6: 11/11；AC-T31-2 = page_test:349 copy-pulse-keeps-order（随 -3/5 组全绿）；AC-T31-5 = connection_status_strip_test 6/6（三态+倒计时+抽屉行+回调+占位） |
| commit 血统 | `git merge-base --is-ancestor 37b5c4d HEAD` → true（两次 sync-merge 在链，含 docs 0c94ead） |
| 范围红线 | `git diff 37b5c4d..HEAD -- packages/ apps/qcopy_desktop` → 0 行 |
| Riverpod 修复 | assistant_providers.dart `state.valueOrNull` ×10；`state.value` 0 处 |
| ARB parity | python3 json：zh 187 = en 187 键集相等 |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## sync-merge 冲突解决记录（两次）

2967309（T-33 b56274f 后）与 7dba5c5（T-36 37b5c4d + docs 0c94ead 后）：均 l10n 层 ARB 键并集（96→131→187 三阶段递增）+ gen-l10n 重生成；其余自动合并。合并后全量 407/407 验证。

## AC 验收（Issue #59）

**AC 6/6 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 6 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T31-1 | ✅ | 7+20：骨架/空/无结果/错误重试 + valueOrNull 真 bug 修复 |
| AC-T31-2 | ✅ | :349 copy 写剪贴板+脉冲+保序（RecordingClipboard 断言） |
| AC-T31-3 | ✅ | 14：发送/失败重试/离线排队/📎 多选/512KB 分流进度 |
| AC-T31-4 | ✅ | 6：PIN 消息+本地镜像+分区+chip 计数 |
| AC-T31-5 | ✅ | strip 6：三态+倒计时+抽屉 hub/device/queue+重试/重配对 |
| AC-T31-6 | ✅ | 11：debounce+5 chip AND+删除撤销+下拉刷新+banner |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #59）。

## 打回记录

无（首次通过；组标签错标以文档化方式接受，与 T-30/T-33 命名差异先例一致）。

## 遗留与移交

1. `pinChannelProvider`/`assistantResyncProvider` throw 占位——T-37 app-startup 接线绑定真实 session（页面惰性读取，接线前可渲染可交互）
2. `MobileDownloadService` 为抽象 seam + Fake——**T-35 (#60) 的直接替换点**（真实现：file_small 落盘 / file_large 懒下载）
3. 文件条目「打开」动作延至 T-35；图片条目复制 no-op（无图片剪贴板 seam）
4. 发送队列进度归因单飞行顺序——并发发送 T-37 后重估
5. 状态条 attempt 1 基显示（内核 0 基 +1）——与桌面语义一致性归 T-37 复核
6. Riverpod `AsyncValue.value` rethrow 陷阱——建议作为团队 lint/规约项（settings 模块 T-36 亦存在同模式代码，已用 valueOrNull）
7. Dismissible 双段动画 650ms+ 泵、SnackBar action 300ms 泵——测试工具经验沉淀

## 结论

**T-31 交付合格。批次全部收官（11/13 完成）。T-35 (#60 大文件懒下载) 已解锁待调度；T-37 (#61) 收官。**
