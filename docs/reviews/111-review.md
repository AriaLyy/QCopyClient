# T-1 Review 报告（issue #111 / PR #118）

- 日期：2026-12-06 · 迭代：小组件（releases/20261206/1.5）
- 任务：快照模型与编排（Dart 纯层）
- 结论：**39/40，合并，AC 2/2，Issue 已关闭**

## 评分明细

| 维度 | 评分 | 依据 |
| --- | --- | --- |
| A 单元测试覆盖 | 9 | 11 门控用例：契约形状/三态连接/空列表/>5000 字全文/恰好 1MiB 边界/超限截断/legacy 裸文件名兜底/图片扩展名→image/12 条上限保序；覆盖异常场景表「正常/输入/业务/边界」（纯层无网络面） |
| B 对照 PRD | 10 | AC-13 编排侧行为完整可测；§8-1 授权架构选型（快照全文 + 1MiB 软上限 + truncated 回退标记） |
| C 对照技术方案 | 10 | arch §3.2 契约逐项一致：schema-1/generatedAt/paired/connection/items≤12；可选字段缺省不出现；UTF-8 预算；保序；FileMetadata 复用；image 类文件无名。接口与 A2A tasks 一致 |
| D 打回 | 10 | 首评，无打回 |

## TDD 证据

- RED：11 用例先行，实现缺失 → `Undefined name 'WidgetSnapshot'` 编译失败
- GREEN：`flutter test test/platform/mobile/widget_snapshot_test.dart` → 11/11（工具链 `D:\ohos\fvm\default` 3.41.10-ohos，flutter-io.cn 镜像）

## 交付

- merge commit：`fc7482b`（PR #118 → releases/20261206/1.5）
- 实现：`apps/qcopy_app/lib/platform/mobile/widget_snapshot.dart`
- 测试：`apps/qcopy_app/test/platform/mobile/widget_snapshot_test.dart`

## 验收（ISSUE_ACCEPTANCE）

| ID | 结果 | 证据 |
| --- | --- | --- |
| AC-T1-1 | ✅ | 11/11 通过（AC-13 三用例：verbatim / 边界 / 超限） |
| AC-T1-2 | ✅ | 同上（契约形状 + 缺省字段不出现 + 保序） |

Issue #111 已关闭（勾选+证据已读回确认）。

## 遗留

无。
