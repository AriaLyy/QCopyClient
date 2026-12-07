# QCopy 移动端小组件 · 需求探索共识（2026-12）

- 依据：与用户的需求探索问答（2026-12-06，一轮四问，其中一问未答按默认口径推进）+ 客户端源码走查
- 范围：QCopyClient 移动端（`apps/qcopy_app` Android 侧）
- 角色：flutter-tdd-orchestrator
- 状态：§2 是用户明确选择的；§3 是编排器按最佳判断采用的默认口径，随 PRD 确认门一并复核；§6 是仍待用户拍板的问题。

---

## 1. 原始需求与背景

用户原话（2026-12-06）：「我需要在移动端实现小组件功能」。

背景走查：手机端目前要用一条同步过来的内容，必须完整打开 app → 在聊天列表找到条目 → 操作。Android 侧没有任何桌面小组件：`AndroidManifest.xml` 没有 `appwidget-provider`，Kotlin 侧只有 `MainActivity.kt`。数据层已就绪——kernel `LocalStore.getRecent / getRecentWithFavorites`（sqflite）与 ledger 三条流（落地 / 收藏变更 / 删除，`clip_ledger.dart`）就是现成的快照数据源与活变更通知。

## 2. 已确认的决定（用户明确选择）

| # | 事项 | 结论 | 来源 |
| --- | --- | --- | --- |
| D1 | 组件形态 | **两个小组件都做**：①「最近剪贴板列表」组件（最近几条摘要，点条目复制）②「混合」组件（最新一条大字展示 + 下方历史列表）。用户原话「需要1、4 两个小组件」 | 问答 Q1 |
| D2 | 点击行为 | **双热区**：点条目内容 = 复制到系统剪贴板；点角标 = 打开 app | 问答 Q2 |
| D3 | 内容类型 | **文本直接展示摘要；图片/文件显示类型标记**（不做缩略图渲染） | 问答 Q3 |

## 3. 采用中的默认口径（随 PRD 确认门复核）

| # | 口径 | 状态 |
| --- | --- | --- |
| A1 | **平台范围 = 仅 Android**（手机 + 平板同一套 AppWidget 实现）。pubspec 描述即 Windows/macOS/Android 一套代码；`ios/` 目录只是脚手架。iOS 小组件是 WidgetKit 完全另一套技术栈，不在本次 | 待确认（PRD AS） |
| A2 | **模块名 =「小组件」**：文档命名 `*-widget-2026-12.*`，分支 `feature/widget-*` | 待确认 |
| A3 | **尺寸**：问答 Q3 未答。「最近列表」组件 4x2 起、可拉伸（拉高多显示条目）；「混合」组件 4x3 起、可拉伸。均支持双向 resize | 待确认 |
| A4 | **图片/文件条目的点击 = 打开 app**：「复制文件」在手机上无语义；把图片写进系统剪贴板需要 content URI + FileProvider 且各输入框粘贴兼容性不明，不在本次。文本条目点内容 = 原生写剪贴板完整内容（非摘要） | 待确认 |
| A5 | **刷新语义**：app 进程存活期间，ledger 三条流（落地/收藏/删除）驱动组件快照即时刷新；app 被杀后组件显示最后一次快照，由系统周期刷新兜底重读快照源。不做常驻前台服务 | 待确认（架构阶段细化） |
| A6 | **空态/未配对态**：未配对显示引导文案（「配对后这里显示剪贴板内容」级），已配对无数据显示「暂无内容」；两种状态下点击都打开 app | 待确认 |
| A7 | **深浅色**跟随系统 | 待确认 |
| A8 | **组件顺序与手机 app 列表一致**（收藏在前、其余按内容时间新→旧），复用 `getRecentWithFavorites` 语义 | 待确认 |

## 4. 现状与缺口（证据）

证据级别：**代码走查** = 读源码得出，尚无运行时证据。

| # | 缺口/现状 | 证据 | 级别 |
| --- | --- | --- | --- |
| G1 | **Android 侧没有任何小组件基建**：manifest 无 `appwidget-provider` receiver，Kotlin 只有 `MainActivity.kt`，无 RemoteViews 布局 | `android/app/src/main/AndroidManifest.xml`、`kotlin/dev/qcopy/qcopy_app/MainActivity.kt` | 代码走查 |
| G2 | **数据源现成**：`LocalStore.getRecent(limit)` / `getRecentWithFavorites(...)`（sqflite）可取最近条目与收藏优先排序；ledger 三条 broadcast 流（`stream` 落地 / `favorites` 收藏变更 / `removals` 删除）提供 app 存活期的活变更通知 | kernel `data/datasources/local_store.dart:185,297,523`；`services/clip_ledger.dart:59-77` | 代码走查 |
| G3 | **复制通道缺口**：现有写剪贴板走 Flutter `Clipboard.setData`（platform channel），只在引擎存活时可用（`android_clipboard.dart:53`）。小组件点击发生在 Flutter 引擎之外 → 必须原生路径（BroadcastReceiver → `ClipboardManager.setPrimaryClip`）。Android 10+ 限制的是后台**读**剪贴板，**写**不受限，接收方 app 前台粘贴不受影响 | `lib/platform/mobile/android_clipboard.dart:43-56` | 代码走查 |
| G4 | **无小组件桥接依赖**：pubspec 无 `home_widget` 或等价物。需新增并按发布管线纪律钉版（toolchain 3.27，参考 share_plus 12.x / file_picker 8.x / receive_sharing_intent 1.8.1 的钉版先例） | `pubspec.yaml`（mobile 段） | 代码走查 |
| G5 | **无常驻前台服务**：manifest 无 foregroundService。小组件不能指望常驻进程推新——刷新语义只能按 A5（存活期推 + 快照 + 系统周期兜底） | `AndroidManifest.xml`（仅 INTERNET/WIFI/CAMERA/通知权限，无 service 声明） | 代码走查 |
| G6 | **测试基建现状**：Dart 侧 `flutter test` 门控成熟；Android 原生（Kotlin）侧无单测基建。TDD 纪律（一切修改先写门控测试）要求架构阶段为 Kotlin 侧定门控方式（Robolectric 单测或明确降级为构建+装机验证并说明理由） | `apps/qcopy_app/test/`（无 android 子目录）、`android/`（无 test 源集） | 代码走查 |

## 5. 范围

**包含**

- Android 两个小组件（「最近列表」4x2 起 /「混合」4x3 起，均可拉伸）。
- 快照链路：Dart 侧快照模型 + 写入 + 存活期推送刷新；原生侧 RemoteViews 渲染。
- 双热区点击：文本条目主体 → 原生写系统剪贴板完整内容（不拉起界面）；角标 → 打开 app。
- 内容类型呈现：文本摘要直接展示，图片/文件类型标记（不做缩略图）。
- 空态/未配对态、深浅色自适应、多实例。
- Dart 侧门控测试；Kotlin 侧门控方式由架构阶段定（G6）。

**不做**

- iOS / OHOS 小组件（A1）。
- 组件内直接发送/分享内容、组件配置界面（configure activity）、锁屏小组件。
- 图片缩略图渲染、把图片/文件写入系统剪贴板（A4，列为 P2 候选另行评估）。
- 常驻前台服务、定时轮询同步。

## 6. 待用户拍板

| # | 问题 | 当前状态 |
| --- | --- | --- |
| Q1 | A3 尺寸默认口径（列表 4x2 / 混合 4x3，可拉伸） | 随 PRD 确认门复核 |
| Q2 | A4 非文本条目点击 = 打开 app | 随 PRD 确认门复核 |
| Q3 | 其余默认口径（A1/A2/A5~A8） | 随 PRD 确认门一并复核 |

## 7. 流程适配说明

- SiYuan MCP 不可用：全部文档落 `docs/design/`，沿用收藏迭代（`intake-favorites-2026-12.md`）确立的模式。
- 子代理未获明确授权：PM、UI、架构、工程各角色由主会话按角色契约依次扮演，每次只读该角色声明的输入。
- 写入后的读回验证：以文件写入工具的成功回执为准。
- 工具链注意（既有教训）：Android release 构建必须 `--no-tree-shake-icons`、用 PATH 的 fvm default 工具链、勿用 `D:\ohos\flutter` 旧 fork。
