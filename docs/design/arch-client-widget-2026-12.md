# 小组件 · 客户端技术方案（2026-12）

- 依据：`docs/design/prd-widget-2026-12.md`（PRD 确认门通过）+ `docs/design/ui-widget-2026-12.md`（UI 确认门通过）
- 范围：`apps/qcopy_app` 的 Android 侧——Dart 快照链路 + Kotlin AppWidget。不涉及中枢、桌面端、iOS
- 角色：架构师
- 状态：**架构确认门已过（2026-12-06）**：整体通过；ARCH-AS-10 用户选定 **home_widget**（本 §3.2/§3.3 已按其修订）；AS-11 纯层 JUnit+装机清单、AS-12 1MB 软上限+回退 随门确认。AS-17（分支名/版本号）随分支门定

---

## 1. 目标与范围

把 PRD 的 17 条验收标准落成两个 Android 桌面小组件：「最近列表」（W1，4x2 起可拉伸）与「混合」（W2，4x3 起可拉伸），双热区点击（文本复制 / 角标开 app），文本摘要直接展示、图片/文件类型标记，深浅色自适应、空态/未配对态、复制 toast、头部连接状态点。

**不做**：iOS/OHOS、组件内发送、缩略图、configure activity、前台服务、中枢与桌面端改动。

## 2. 总体形状：两个世界，一个契约

小组件点击发生在 **Flutter 引擎之外**（launcher 直接拉起 app 进程里的 BroadcastReceiver），渲染由 **系统** 触发（onUpdate），都不经过 Dart。整个功能因此是两个世界：

- **Dart 世界**（app 进程，引擎活着）：从 ledger/连接态编排**快照**，原子写入文件， poking 原生刷新。
- **Kotlin 世界**（同一进程，由系统/launcher 拉起，无引擎）：读快照 → RemoteViews 渲染；处理点击 → 写剪贴板 / 开 app / toast。

两个世界唯一的耦合面是**快照 JSON 契约**（§3.2）+ 打开 app 的 launcher intent。除此之外零共享：Kotlin 不读 sqflite（不对 kernel schema 产生耦合），Dart 不碰 RemoteViews。

## 3. 架构设计

### 3.1 分层与模块（Clean Architecture 映射）

Dart 侧按 app 现状（presentation/domain/data + platform/services 分层）落位，不新造层：

```
lib/
├── platform/mobile/
│   ├── widget_snapshot.dart      # 纯层：快照模型 + 编排器 + JSON 编解码（零 flutter import，可 dart test）
│   ├── widget_bridge.dart        # 平台接缝：WidgetGateway 接口 + HomeWidgetGateway 适配器（包 home_widget 静态调用，接口可 mock）
│   └── ...
└── services/
    └── widget_snapshot_writer.dart  # 编排落地：原子写 + poke + 失败保旧 + pipeline 日志
```

触发接线（订阅 ledger 三流、连接态、启动首写、防抖）落在现有 DI/startup 装配处，不新增全局单例。

Kotlin 侧（`android/app/src/main/kotlin/dev/qcopy/qcopy_app/widget/` 新包）：

```
widget/
├── WidgetSnapshot.kt             # 纯数据类 + org.json 解析（运行时用平台 org.json，测试用 testImplementation 的真 org.json）
├── WidgetSnapshotMapper.kt       # 纯逻辑：快照 + 目标高度 → 展示行模型（可见行数/类型记号/状态点语义/空态判定），零 android.* import，JUnit 门控
├── QCopyListWidgetProvider.kt    # W1 AppWidgetProvider：渲染 + onReceive(ACTION_COPY/ACTION_OPEN)
├── QCopyHybridWidgetProvider.kt  # W2 AppWidgetProvider：共用 mapper 与接收逻辑
└── WidgetGlyphs.kt               # 语义记号 → 资源 id 映射（R.drawable/R.string/R.color，唯一含 android 依赖的薄壳）
```

res：`xml/widget_list_info.xml`、`xml/widget_hybrid_info.xml`、`layout/`（根布局、W1 行、W2 下区行、空态共用）、`values/` + `values-night/`（色彩）+ `values/`+`values-zh/`（组件字符串：空态/未配对/已复制 toast/「图片」）。图标为 vector drawable（logo、image/description/folder_zip outlined 字形，与 UI §5 一致）。

### 3.2 快照契约（本功能的「API」）

单一载体：Android SharedPreferences（经 `home_widget` 的约定存储，prefs 名 `home_widget`），键 `widget_snapshot`，值 = 快照 JSON 字符串。Dart 侧经薄适配器调 `HomeWidget.saveWidgetData`；Kotlin 侧经 `HomeWidgetPlugin.getData(context).getString("widget_snapshot", null)` 读——**两端都以 home_widget 的约定路径为准，不自行发明存储位置**。写入原子性由 SharedPreferences 语义保证（commit 成功才可见，失败保旧）。

```json
{
  "schema": 1,
  "generatedAt": 1765000000000,
  "paired": true,
  "connection": "online",
  "items": [
    {
      "key": "64 位十六进制内容键",
      "kind": "text | image | document | archive | other",
      "text": "完整原文（仅文本条目；超过 1MB 软上限时省略本字段并置 truncated=true）",
      "name": "文件名（仅非文本条目；图片条目无此字段）",
      "truncated": false
    }
  ]
}
```

要点：

- **排序在 Dart 侧完成**（复用 `getRecentWithFavorites` 的收藏优先语义），Kotlin 按数组顺序渲染，不重复实现排序。
- **条目上限 12**（两组件最大可见行数并集 + 冗余；W1 最多 6 行、W2 最多 1+4 行）。
- **文本随行带完整原文**（AC-13）：单条软上限 1MB，超限条目正常展示（TextView 自截），点击复制回退为打开 app（ARCH-AS-12，待确认）。
- **显示截断交给 TextView**（maxLines + ellipsize），Dart 不预切摘要，快照里只有原文。
- **l10n 分工**：快照只带语义（kind/连接态/配对态），所有人类可读文案（空态、未配对、已复制、「图片」字样）由 Kotlin 从 Android 资源取——系统语言切换后下次渲染即新语言。组件文案与 app 的 arb 是两个来源，只允许组件文案进 Android res（数量个位数，重复风险低）。
- **schema 不识别**（>1 或字段形状不对）→ Kotlin 整体忽略快照渲染空态，不崩溃；写侧永远从 schema:1 开始（无兼容包袱，沿用 D9 口径）。

### 3.3 桥（home_widget，2026-12-06 用户选定）

依赖 `home_widget`（钉版：候选 `^0.7.0`，T-2 实装时以 toolchain 3.27 + flutter-io.cn 镜像实测钉住确切版本，沿用 receive_sharing_intent 1.8.1 式的钉版纪律）。它取代自写桥的两件事：

| home_widget API | 语义 |
| --- | --- |
| `HomeWidget.saveWidgetData('widget_snapshot', json)` | 写 SharedPreferences 快照（含原子可见性语义） |
| `HomeWidget.updateWidget(qualifiedAndroidName: …)` × 2 | 对两个 provider 发 `APPWIDGET_UPDATE`（即原「poke」）；失败静默吞掉+日志，系统侧 onUpdate 兜底 |

测试面保持不变：Dart 侧定义 `WidgetGateway` 接口（`save(snapshotJson)` / `refresh()`），`HomeWidgetGateway` 薄适配器包住 home_widget 静态调用（适配器唯一职责是包静态，无逻辑），生产/测试实现互换（LSP）。Kotlin 纯层与 mapper 不受影响（读的是 JSON 字符串，与存储载体无关）。

### 3.4 数据流与刷新（PRD P0-4）

数据源：`store.getRecentWithFavorites(unpinnedLimit: 12, favoriteLimit: 12)`（收藏优先语义已内建）+ `liveConnectionStatusProvider`（状态点）+ 现有配对状态判定（paired）。

触发 → 编排 → 原子写 → poke，全程 **300ms 防抖**合并突发（连发多条落地只写一次）：

| 触发 | 来源 |
| --- | --- |
| 内容落地 | `ClipLedger.stream` |
| 收藏变更 | `ClipLedger.favorites` |
| 删除 | `ClipLedger.removals` |
| 连接/配对状态变化 | `liveConnectionStatusProvider` 及配对状态的监听 |
| 启动 | DI 装配完成后的首次写入（bootstrap 后 store 可用即写） |

系统侧兜底：`updatePeriodMillis = 0`（禁周期唤醒，ARCH-AS-14）——app 死后快照不会变，周期刷新无意义；组件尺寸变化与设备重启由系统 `onUpdate` 触发，读的是同一文件。

### 3.5 点击复制链路（PRD P0-3 / AC-3 / AC-16）

```
launcher 点击文本行主体
  → PendingIntent.getBroadcast（显式指向 provider 类，ACTION_WIDGET_COPY + EXTRA_KEY，exported=false 可达——PendingIntent 以本 app 身份派发）
  → provider.onReceive → goAsync()
  → 读快照（SharedPreferences 经 HomeWidgetPlugin）→ 按 key 查条目 → text 存在且未截断
      → ClipboardManager.setPrimaryClip(ClipData.newPlainText)
      → Toast(R.string.widget_copied)（全版本一致，UI 门确认；Android 13+ 系统预览浮层照常叠加）
  → text 缺失/截断（>1MB 软上限）→ 回退打开 app（launcher intent），记日志
```

Android 10+ 的剪贴板限制针对**后台读**；**写**（`setPrimaryClip`）不受限，目标输入框前台粘贴正常。角标与图片/文件行主体 → `PendingIntent.getActivity`（launcher intent，MainActivity 已是 singleTop）。

### 3.6 Kotlin 纯层与门控（intake G6 的答案）

- `WidgetSnapshotMapper` 是唯一有逻辑的 Kotlin 类：输入（快照数据 + 目标高度档位）→ 输出（行模型：条目、行型、类型记号语义、状态点语义、空态/未配对判定）。**零 android.* import**，JUnit 直接测（门控测试先行，RED→GREEN）。
- org.json 在运行时由 Android 平台提供；单元测试用 `testImplementation("org.json:json:…")` 提供真实现——**生产零新增依赖**，测试依赖仅进 testImplementation。
- `QCopyWidgetProvider` 壳层（RemoteViews 拼装、PendingIntent、toast）无单测，验证走**构建通过 + 装机清单**（逐条对应 AC，见任务表 verification 列）。不引 Robolectric（首跑需下载 android-all 镜像、CI 不稳），ARCH-AS-11 待确认。

### 3.7 日志（PRD P1-1）

- Dart 侧：编排触发来源、查询条数、写入结果、poke 结果各一行，走 app 现有 logger（与收藏 P1-3 同一设施），日志不含内容正文。
- Kotlin 侧：复制成功/回退开 app/快照解析失败各一行 `Log.i("qcopy_widget", …)`（adb 可查）；如实记录差异：Kotlin 侧不写 Dart 的 pipeline 日志文件（引擎外无此设施），排障口径 = `adb logcat -s qcopy_widget`。

### 3.8 错误处理

| 场景 | 处理 |
| --- | --- |
| 快照 JSON 损坏 / schema 不识别 | Kotlin 忽略 → 渲染空态；不崩溃 |
| 快照键缺失（首次安装未写过） | 空态 |
| Dart 写失败（prefs 写入异常） | 保旧值 + 日志（PRD P1-3），不抛到调用面 |
| updateWidget 失败（引擎不在/插件异常） | 静默吞掉 + 日志；系统 onUpdate 兜底 |
| 复制时按 key 查不到条目（快照刚被并发替换） | 重读一次；仍无 → 静默结束 + 日志 |
| `setPrimaryClip` 抛异常 | 捕获 → 日志，不崩溃（无 toast） |

## 4. 架构图

### 4.1 组件图

```plantuml
@startuml
title 小组件 · 组件图（依赖方向：Kotlin 壳 → 纯层；Dart services → platform 接缝）

package "Dart（app 进程，引擎活着）" {
  [ledger 三流\nClipLedger] as Ledger
  [liveConnectionStatusProvider] as Conn
  [widget_snapshot_writer\nservices 层] as Writer
  [widget_snapshot\n纯层：模型+编排+编解码] as Model
  [widget_bridge\nMethodChannel 接缝] as Bridge
}

package "Kotlin（同进程，系统/launcher 拉起，无引擎）" {
  [QCopyListWidgetProvider\nW1 壳] as P1
  [QCopyHybridWidgetProvider\nW2 壳] as P2
  [WidgetSnapshotMapper\n纯层，JUnit 门控] as Mapper
  [WidgetSnapshot\norg.json 解析] as KSnap
  [WidgetGlyphs\n记号→资源] as Glyphs
}

database "SharedPreferences\nhome_widget / widget_snapshot\n（JSON 串，唯一契约面）" as Snap

Ledger --> Writer
Conn --> Writer
Writer --> Model
Writer --> Bridge
Writer --> Snap : 原子写
Bridge --> P1 : update poke
Bridge --> P2
Snap --> KSnap : onUpdate / 点击时读
KSnap --> Mapper
Mapper --> Glyphs
Glyphs --> P1
Glyphs --> P2
P1 --> Snap : 点击读
P2 --> Snap
@enduml
```

### 4.2 时序图（落地刷新 + 点击复制）

```plantuml
@startuml
title 落地刷新（存活期）与点击复制（引擎外）
participant "PC/中枢" as Hub
participant "Dart\nwriter" as W
participant "快照文件" as F
participant "Kotlin\nprovider" as K
participant "系统剪贴板" as CB

Hub -> W : 内容落地（ClipLedger.stream）
W -> W : 300ms 防抖 → getRecentWithFavorites(12,12)\n+ 连接态 → 编排快照
W -> F : 写 .tmp → rename（原子）
W -> K : channel 'qcopy/widget'.update
K -> F : 读快照 → mapper → RemoteViews
K --> Hub : 组件已更新（秒级，AC-5）

actor User as U
U -> K : 点文本行主体（PendingIntent，引擎外）
K -> F : 读快照，按 key 查
K -> CB : setPrimaryClip(完整原文)
K --> U : Toast「已复制」+ Android13+ 系统预览
@enduml
```

模块数 4~6：组件图 + 时序图已覆盖；无部署面变化（同一 APK），省部署图。

## 5. 任务拆分

> 薄片原则：每个任务独立可交付、可验证。T-1 先钉快照契约（含 JSON schema），跨栈任务（T-4/T-5/T-6）只依赖契约不依赖 Dart 实现。

### T-1 快照模型与编排（Dart 纯层）

- module: `lib/platform/mobile/widget_snapshot.dart` + `test/platform/mobile/widget_snapshot_test.dart`
- 职责：快照数据模型、从条目列表+连接态+配对态编排快照、JSON 编解码、单条 1MB 软上限与 truncated 标记、收藏优先排序输入。
- interfaces: `WidgetSnapshot`、`WidgetSnapshotComposer.compose(items, connection, paired)`、`encode/decode`
- acceptance_checklist: AC-13（编排层：>5000 字原文随行；>1MB 置 truncated 且省略 text）；支撑项：schema 字段齐、上限 12 条、排序保持输入序。
- verification: `flutter test test/platform/mobile/widget_snapshot_test.dart`（RED→GREEN）

### T-2 快照写入与桥（services 层）

- module: `lib/services/widget_snapshot_writer.dart`、`lib/platform/mobile/widget_bridge.dart` + 对应 test、`pubspec.yaml`（home_widget 钉版）
- 职责：`WidgetGateway` 接口 + `HomeWidgetGateway` 适配器（`saveWidgetData`/`updateWidget`）；写入失败保旧、updateWidget 失败静默吞错、pipeline 日志（不含正文）；home_widget 版本以 toolchain 3.27 实测钉住。
- acceptance_checklist: 支撑项（PRD P1-3 快照写失败保旧；P1-1 日志行）。
- verification: `flutter test`（fake gateway：写成功/写失败保旧/refresh 异常不抛）+ `flutter pub get` 解析锁定版本

### T-3 存活期刷新接线（DI 装配）

- module: `lib/core/di/app_startup.dart`（或同级装配文件）+ test
- 职责：订阅 ledger 三流 + 连接态 + 启动首写 → 300ms 防抖 → T-2 写入；订阅生命周期管理（取消、重复装配幂等）。
- acceptance_checklist: AC-5（落地秒级刷新）、AC-14（删除反映）、AC-15（收藏变更排序更新）。
- verification: `flutter test test/core/di/…`（fake ledger 流驱动，断言 writer 收到编排结果；AC-5 的端到端秒级以装机清单复核）

### T-4 Kotlin 纯层：快照解析与行编排

- module: `android/…/widget/WidgetSnapshot.kt`、`WidgetSnapshotMapper.kt` + `android/app/src/test/…`
- 职责：org.json 解析（schema 校验、损坏忽略）；高度档位 → 可见行数；类型记号语义；空态/未配对判定；状态点语义。
- acceptance_checklist: 支撑项（AC-1/2/9/10 的判定逻辑层；AC-6 的「损坏不崩」逻辑层）。
- verification: `./gradlew testDebugUnitTest`（门控先行：RED→GREEN；testImplementation junit + org.json）

### T-5 W1「最近列表」组件壳

- module: `android/…/widget/QCopyListWidgetProvider.kt`、`WidgetGlyphs.kt`、res/xml + layout + values + manifest
- 职责：W1 provider、RemoteViews 拼装、双热区 PendingIntent、复制+toast、回退开 app、深浅色、空态/未配对、状态点。
- acceptance_checklist: AC-1、AC-3、AC-4、AC-6、AC-7、AC-8、AC-9、AC-10、AC-11、AC-16、AC-17。
- verification: 纯层单测复用 T-4；`flutter build apk --debug` 构建绿；装机清单逐条（真机：AC-3 后台复制+toast、AC-4 角标、AC-7/8 两态、AC-11 深浅色切换、AC-16 toast、AC-17 状态点、AC-6 杀进程后组件不白屏）

### T-6 W2「混合」组件壳

- module: `android/…/widget/QCopyHybridWidgetProvider.kt`、W2 布局与 res
- 职责：W2 provider（上区大字 + 下区小行，共用 mapper/接收逻辑）、注册与预览。
- acceptance_checklist: AC-2。
- verification: T-4 单测 + 构建 + 装机清单（AC-2 渲染、上区复制热区、下区双热区）

### T-7 端到端验收与文案补齐

- module: l10n arb（若组件引导需 app 内入口文案）、`docs/design/*-widget-*` 验收清单、全量回归
- 职责：AC-12 多实例核对；17 条 AC 全量复核（单测 + 装机清单逐条记录证据）；发布构建纪律核对（`--no-tree-shake-icons`、fvm default 工具链）。
- acceptance_checklist: AC-12；AC-1~AC-17 全量复核。
- verification: 全量 `flutter test` + `./gradlew testDebugUnitTest` + 装机清单证据落 `docs/design/acceptance-widget-2026-12.md`

### 17 条 AC 分配核对

AC-1→T-5、AC-2→T-6、AC-3→T-5、AC-4→T-5、AC-5→T-3、AC-6→T-5、AC-7→T-5、AC-8→T-5、AC-9→T-5、AC-10→T-5、AC-11→T-5、AC-12→T-7、AC-13→T-1、AC-14→T-3、AC-15→T-3、AC-16→T-5、AC-17→T-5。全部 17 条已分配，无遗漏、无重复归属。

## 6. 任务依赖图

```plantuml
@startuml
T-1 → T-2
T-1 → T-4
T-2 → T-3
T-2 → T-5
T-4 → T-5
T-5 → T-6
T-3 → T-7
T-6 → T-7
@enduml
```

```json
{"T-1": [], "T-2": ["T-1"], "T-3": ["T-2"], "T-4": ["T-1"], "T-5": ["T-4", "T-2"], "T-6": ["T-5"], "T-7": ["T-3", "T-6"]}
```

无环。跨栈并行窗口：T-4 可在 T-2 完成前启动（只依赖 T-1 钉的契约）。

## 7. SOLID 自检

| 项 | 检查 | 结论 |
| --- | --- | --- |
| SRP | writer 只管落盘、bridge 只管通道、mapper 只管编排、provider 只管渲染与点击，各一句话可述 | ✅ |
| LSP | `WidgetBridge` 接口的生产/测试实现可互换；mapper 输入输出稳定 | ✅ |
| DIP | Dart 纯层零 flutter import；Kotlin 纯层零 android.* import；两端只依赖 JSON 契约 | ✅ |
| ISP | 桥只有两个方法，无被迫依赖 | ✅ |
| LoD | provider 不查 sqflite、Dart 不碰 RemoteViews；跨界只经快照文件 | ✅ |
| OCP | 新增组件形态 = 新增 provider + res，不改既有类（T-6 未改 T-5 的类，只共用） | ✅ |
| 简洁优先 | Dart 3 个新文件 + 接线；Kotlin 5 个类；无新生产依赖、无新服务组件 | ✅ |
| 精准修改 | task.module 边界精确；T-3 触碰的装配文件是唯一与既有代码交叠点 | ✅ |

## 8. 假设清单

- ARCH-AS-10: **已确认（2026-12-06 用户选定）**：桥 = `home_widget` 钉版（§3.3 已按其修订：saveWidgetData 传快照 + updateWidget poke；Dart 侧以 `WidgetGateway` 接口保持可测）。
- ARCH-AS-11: 假设: Kotlin 门控 = 纯层 JUnit（org.json 仅 testImplementation）+ 壳层装机清单；不引 Robolectric。 影响: 壳层行为无自动化覆盖，靠装机清单人证。 替代方案: 加 Robolectric（CI 首跑需拉 android-all，稳定性存疑）。
- ARCH-AS-12: 假设: 文本随行完整原文，单条软上限 1MB，超限点击回退开 app（AC-13 在 5000 字级自动化验证，超 1MB 场景靠回退保证不失效）。 影响: 超过 1MB 的巨型文本从组件复制退化为开 app。 替代方案: 上限调大/调小，或点击时原生查库（否决：schema 耦合）。
- ARCH-AS-13: 假设: 渲染用预拼 RemoteViews（≤6 行 addViews），不用 RemoteViewsService 集合视图。 影响: 行数有硬上限（本就是 6）。 替代方案: 无（集合视图是为大列表设计的，这里过重）。
- ARCH-AS-14: 假设: updatePeriodMillis=0 禁周期唤醒。 影响: 无（快照不变则刷新无意义；尺寸变化/重启由系统 onUpdate 兜底）。 替代方案: 30min 周期兜底（纯耗电，无收益）。
- ARCH-AS-15: 假设: 状态点数据源 = `liveConnectionStatusProvider`，paired 判定复用现有配对状态源。 影响: 无。 替代方案: 无。
- ARCH-AS-16: 假设: 组件文案的 l10n 放 Android res（values/ + values-zh/），与 app 的 arb 分离。 影响: 两处文案来源并存（组件文案数量个位数）。 替代方案: 无合理替代（引擎外取不到 arb）。
- ARCH-AS-17: **已确认（2026-12-06）**：release 分支 `releases/20261206/1.5`（版本 1.5，收藏迭代 1.4 顺延；已推 Gitea）。任务分支按编排器契约 `feature/{issue号}`，worktree 目录 `QCopyClient-worktrees/feature-{issue号}`，一律从 master 切出。

## 9. 实施对照（as-built，2026-12-07）

T-1 至 T-6 已合并（PR #118–#124）。下表列出实现与 §3 的出入，**以代码为准**；#115 / #116 / #117 的装机验收尚未执行。

| 处 | §3 写的 | 实际 | 原因 |
| --- | --- | --- | --- |
| 快照读取 | Kotlin 经 `HomeWidgetPlugin.getData(context)` 读 | `WidgetRenderer.readSnapshot` 用字面量读同名 prefs（`HomeWidgetPreferences` / 键 `widget_snapshot`） | 插件的 `PREFERENCES` 是 internal 常量；两处字面量由 T-2 的桥测试与 `WidgetSnapshotParserTest` 各自钉住 |
| Kotlin 文件 | §3.1 列 5 个类 | 另增 `WidgetRenderer`（两组件共享的壳逻辑）、`WidgetEntryModel`（行的显示文本 / 是否显示图标 / 点击动作 + 行数预算，纯层）、`WidgetHybridPlanner`（W2 一次渲染的呈现决策，纯层） | 把「显示什么、点了做什么」从 android 依赖里拿出来，才能用 JUnit 门控（ARCH-AS-11） |
| 行布局 | 「[类别图标 20dp][摘要][角标 20dp]」 | FrameLayout：`widget_row_body` 覆盖整行（右侧留 44dp），44×44 角标区叠在右端 | 主体必须覆盖整行才是双热区；原实现文本行左侧 44dp 空着且不可点（PR #123 修正） |
| 复制点击归属 | 每个 provider 自己应答 | 两个组件的复制点击都由 `QCopyListWidgetProvider` 应答 | T-6 不改 T-5 的文件（OCP）；共享的 `copyPendingIntent` 指向它 |
| W1 默认行数 | 4x2 显示 2 条 | 4x2（按 Android 格高换算约 110dp）按 48dp 行高只放得下 **1 条**；4x3 起 2 条，4x6 封顶 6 条 | 规格与格高算术不符（2 条需约 152dp）。待真机量到启动器实际报告的高度后，由用户定起始尺寸 |
| 基线 | — | release 分支含 15 个未跟踪源文件的快照（`e5affee`；其中 3 个与已提交实现不匹配的测试文件已撤回，`b70b17e`） | master 自 `125c2cd` 起已提交代码引用未入库文件，干净检出无法编译；master 本身未动 |
| 全量回归 | 全绿 | Flutter 1422 过 / 2 跳过 / 3 败，**均为基线既有**（在无小组件接线的 `e5affee` 上对照复现）；Kotlin 37/37 | 见下 |

### 全量回归里的 3 个基线既有失败

- `features/assistant/assistant_page_test.dart`「entrance fade — a newly arrived item fades in」：稳定失败（`Bad state: Too many elements`）。
- `core/di/app_startup_providers_test.dart`「unpaired → paired SqfliteLocalStore continuity」×2：时序敏感，同文件五次跑出 2/2/2/1/1 个失败（测试在 ACK 落库前只让出 40 次零时长事件循环）。

两者对应的源文件与测试文件在主检出里都是「已修改未提交」状态，修复可能就在那里；本迭代未处理，需用户决定。

### 尚未实测的点

- 接收器内「回退打开 app」（快照在点击与渲染之间被替换、或条目超过 1MiB）在 Android 10+ 可能被后台启动 Activity 的限制拦下。主路径不受影响：非文本行、角标、空态用的都是 launcher 直接发送的 Activity PendingIntent。
- HyperOS 的组件选择器行为，以及它给 4x2 / 4x3 实际报告的高度。
