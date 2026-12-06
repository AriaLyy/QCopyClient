# T-2 Review 报告（issue #112 / PR #119）

- 日期：2026-12-06 · 迭代：小组件（releases/20261206/1.5）
- 任务：快照写入与桥（services 层，home_widget 接入）
- 结论：**39/40，合并，AC 1/1（支撑项），Issue 已关闭**

## 评分明细

| 维度 | 评分 | 依据 |
| --- | --- | --- |
| A 单元测试覆盖 | 9 | 10 用例：桥 5 例把 home_widget 0.10.0 通道契约钉死（saveWidgetData/updateWidget 参数形状、null→false、异常透传、双 provider poke）；写入器 5 例（happy/保旧/refresh 吞错/日志无正文）。异常场景表全覆盖 |
| B 对照 PRD | 10 | P1-3 失败保旧不抛调用面、P1-1 日志不含正文，均有测试坐实 |
| C 对照技术方案 | 10 | §3.3 逐项一致：gateway 接口 + 薄适配器、prefs 键与 provider 限定名常量、home_widget 0.10.0 精确钉版（注释含链路实录） |
| D 打回 | 10 | 首评（测试文件自身类型接线修一处，非实现返工） |

## TDD 证据

- RED：10 用例先行 → `Undefined name 'HomeWidgetGateway'` / 找不到 `widget_snapshot.dart` 编译失败
- GREEN：`flutter test test/platform/mobile/widget_bridge_test.dart test/services/widget_snapshot_writer_test.dart` → 10/10
- 依赖 #111：以 merge release 分支方式带入 T-1（worktree 切自 master 的既定隔离问题的标准解法）

## 交付

- merge commit：`bef1044`（PR #119 → releases/20261206/1.5）
- 实现：`lib/platform/mobile/widget_bridge.dart`、`lib/services/widget_snapshot_writer.dart`
- 依赖：`pubspec.yaml` +`home_widget: 0.10.0`（pubspec.lock 不入库，本仓库钉版纪律在 pubspec 注释）
- 测试：`test/platform/mobile/widget_bridge_test.dart`、`test/services/widget_snapshot_writer_test.dart`

## 验收（ISSUE_ACCEPTANCE）

| ID | 结果 | 证据 |
| --- | --- | --- |
| AC-T2-1 | ✅ | 10/10 通过：save 失败保旧且不 refresh（两种失败形态）、refresh 失败吞掉、日志行断言不含 clip 正文且非空（PRD P1-3 / P1-1） |

Issue #112 已关闭（勾选+证据已读回确认）。

## 遗留

无。
