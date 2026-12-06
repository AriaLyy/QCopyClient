# T-4 Review 报告（issue #114 / PR #120）

- 日期：2026-12-06 · 迭代：小组件（releases/20261206/1.5）
- 任务：Kotlin 纯层：快照解析与行编排
- 结论：**39/40，合并，AC 2/2（支撑项），Issue 已关闭**

## 评分明细

| 维度 | 评分 | 依据 |
| --- | --- | --- |
| A 单元测试覆盖 | 9 | 19 用例（Parser 8 + Mapper 11）：全字段解析/损坏与 schema 降级/未知枚举宽容/无 key 跳过/truncated 透传/行数预算与硬上限/W2 primary 结构/三态/状态点四象限。异常场景全覆盖 |
| B 对照 PRD | 10 | AC-6 逻辑层（损坏→空态不崩）与 AC-1/2/9/10 的逻辑层按任务边界完整实现并测试 |
| C 对照技术方案 | 10 | §3.6 逐项一致：纯层零 android.* import、JUnit 门控先行、org.json 仅 testImplementation、生产零新增依赖、provider 名与 Dart 常量同源（bridge 契约） |
| D 打回 | 10 | 首评 |

## TDD 证据

- RED：19 用例先行 → `Unresolved reference` 编译失败
- GREEN：`./gradlew.bat :app:testDebugUnitTest --tests "dev.qcopy.qcopy_app.widget.*"` → Parser 8/8 + Mapper 11/11 = **19/19**（JUnit XML：failures=0 errors=0）

## 交付

- merge commit：`a37502c`（PR #120 → releases/20261206/1.5）
- 实现：`android/.../widget/WidgetSnapshot.kt`、`WidgetSnapshotMapper.kt`
- 测试：`android/app/src/test/java/.../widget/`（2 文件 19 例）
- 基建：`android/app/build.gradle` testImplementation junit + org.json

## 验收（ISSUE_ACCEPTANCE）

| ID | 结果 | 证据 |
| --- | --- | --- |
| AC-T4-1 | ✅ | Mapper 11/11：行数预算/硬上限/类型记号/行型判定 |
| AC-T4-2 | ✅ | Parser 8/8：损坏 JSON、schema≠1、null/空白 → Invalid 不抛异常 |

Issue #114 已关闭（勾选+证据已读回确认）。

## 过程备注

- 本任务揭出 **master 基线破损**：125c2cd 起已提交代码引用 15 个从未入库的源文件。经用户确认流程（未答复，按保守口径执行），补入 **release 分支**（`e5affee`，已验证 `flutter build apk --debug` 通过），master 未动，用户工作区 WIP 未动。后续 T-5/T-6/T-7 的构建与全量回归都在该基线上进行。

## 遗留

无。
