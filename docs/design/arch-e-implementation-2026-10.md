# QCopy 方案 E 落地 · 架构设计与任务分解（2026-10）

- 依据：`docs/design/prd-e-implementation-2026-10.md`（增量 PRD）+ `docs/design/desktop-tablet-ui-redesign-2026-10.md`（决策记录）+ `docs/design/previews/qcopy-ui-E-rail.html`（视觉基准）
- 代码基准：`apps/qcopy_app`（148 dart 文件），本文所有行号均为实测（2026-10 快照）
- 角色：高见远（架构师）

---

## Part A · 实现方案

### 1. 现状盘点（实测结论）

| 事实 | 证据（实测行号） |
| --- | --- |
| 状态管理为 **flutter_riverpod 2.6**（Notifier/StateNotifier + StateProvider seam），全程无 Bloc/ChangeNotifier 业务层 | `pubspec.yaml:21`、`assistant_providers.dart`、`file_list_providers.dart`、`history_popup_providers.dart` |
| 路由是一条**扁平路由栈**：`MaterialApp.routes` 六条 + `home: StartupGate`；托盘/热键经 `windowIntentBus` → `WindowIntentShell`（位于 `builder`，Navigator 之上）做 `pushNamed` | `core/router/app.dart:190-201`、`core/router/window_shell.dart:64-90` |
| 断点只切主题密度：`LayoutBuilder` 内 `desktop = maxWidth >= kQCopyWideBreakpoint` → 换 `QCopyTheme.desktopLightTheme`，不切布局 | `core/router/app.dart:156-161` |
| 断点常量 `kQCopyRegularBreakpoint=480`、`kQCopyWideBreakpoint=640`；`showsRail`（`wide` 才为 true）定义后**无人消费** | `core/theme/qcopy_style_profile.dart:38,41,143` |
| `QCopyStyleScope`（fluent/macos 两家族）已在每个页面根部使用，`QCopyStyleProfile` 以 surface 实际宽度推导行高/密度——**这是本次布局切换的天然挂点** | `qcopy_style_profile.dart:242-282`、`assistant_page.dart:167`、`history_popup_page.dart:259` |
| `bubbleMaxWidth=280` 定义在移动端 token 类 `QCopyCompactDimens`（570 行），被 `qcopy_item_row.dart:441,461` 全平台无条件消费 | `core/theme/qcopy_ui_tokens.dart:570`、`presentation/shared/widgets/qcopy_item_row.dart:441,461` |
| Ctrl+K 全局热键已通：`hotkey_manager` 注册 → `windowIntentBus` 发 `WindowIntent(history, popup)` → push 路由 + `setAlwaysOnTop`；`onWindowBlur` 时若栈顶是 history 则 `windowManager.hide()` | `core/di/desktop_providers.dart:226-250`、`window_shell.dart:74-89`、`main.dart:130-141` |
| 历史小窗 380×480 是**路由页面**而非独立 OS 窗口，键盘 ↑↓/Enter/Esc/⌘⌫/⌘P 在页内 `Focus.onKeyEvent` 处理，数据来自 `clipHistoryNotifierProvider`（pinnedItems + recentItems） | `history_popup_page.dart:43-46,179-232` |
| 聊天页上下文菜单是 `showModalBottomSheet`（809-888 行），动作集：打开/隔空分享/下载/置顶·取消置顶/复制到剪贴板(仅文本)/删除/取消 | `features/assistant/assistant_page.dart:809-888` |
| 聊天输入条 "+" 弹 modal bottom sheet（发送文件/发送图片），pick 即发送；草稿回填走 `composerDraftProvider` | `features/assistant/widgets/assistant_input_bar.dart:80-112,240-249` |
| 文件页 720×560 单列列表（`QCopyItemRow`），搜索/筛选/下载生命周期都在 `fileListNotifierProvider`，「下载中 N」在 AppBar | `features/files/file_list_page.dart:46-53` |
| 桌面默认窗口 480×320；托盘常驻（close→hide）；全屏图片查看器（photo_view）已存在且 PRD 要求照旧 | `main.dart:35`、`presentation/shared/widgets/image_viewer.dart` |
| 配对数据 seam：`loadedSessionConfigProvider`（SyncSessionConfig：hub host/port/deviceId）、`fingerprintStoreProvider`（TOFU 指纹）、`liveConnectionStatusProvider`（连接三态） | `core/di/sync_providers.dart:87-102,241-246` |
| l10n 关键 key 已存在：`filterAll/filterText/filterImage/filterFile`（682-694）、`settingsFingerprintLabel`=「当前信任指纹（前 8 字节）」(91)、`itemShareAction`=「隔空分享」、`itemCopyAction`=「复制到剪贴板」 | `lib/l10n/app_zh.arb` |

### 2. 总体方案

**核心决策：外壳不是新路由体系，而是包在 Navigator 外面的常驻组件。**

现有扁平路由栈、`StartupGate`、`WindowIntentShell`、`ShellRouteTracker`、配对重定向（#7 修复）全部保留不动。外壳以两层最小侵入插入：

```
MaterialApp.builder
  └─ WindowIntentShell（不动）
       └─ QCopyDesktopShell（新增，唯一插入点）
            ├─ 宽度 < 480（或手机档）：直接返回 child（Navigator），现状零回归
            └─ 宽度 ≥ 640：Row[ ShellNavRail(236/212/72) | VerticalDivider | Expanded(child) ]
```

- **Tab 切换 = 路由操作**：rail 项点击执行 `pushNamedAndRemoveUntil(route, (r) => r.isFirst)`（弹回 StartupGate 底再 push 目标页），与扁平栈天然兼容，不需要 StatefulShellRoute 大改。
- **选中态 = 复用 `ShellRouteTracker`**：把它从裸 `NavigatorObserver` 升级为 `ChangeNotifier`（在 didPush/didPop/didRemove/didReplace 里 `notifyListeners`），rail 用 `AnimatedBuilder` 监听 `topRouteName` 反推选中项。不新增影子状态，配对页/撤销页/历史面板等 push 覆盖时 rail 自动失去选中。
- **配对向导 / Revoked / 历史面板继续全窗覆盖**：它们 push 在 Navigator 上，天然盖住两栏外壳——现有行为零改动。

**断点升级为切布局**（P0-2）——新增 `QCopyShellMode` 解析器，与现有 480/640 断点的关系：

| 宽度（逻辑像素） | 手机/移动 host | 桌面 host（Windows/macOS） | 含义 |
| --- | --- | --- | --- |
| < 480 | `none`（现状） | `none` | 移动布局，零回归（AC5） |
| 480–639 | `none`（现状） | **`iconRail`（72px，P1-1）** | 桌面窄窗档：「窄于阈值时启用」，阈值即 640 |
| 640–999 | —（Android 平板落此档） | `tablet`（212px） | 平板档：同套两栏收窄（AC1/AC4） |
| ≥ 1000 | — | `desktop`（236px） | 桌面完整档 |

- `showsRail` 死 token 真正落地：`QCopyStyleProfile.showsRail` 改为「外壳已挂载」语义（`shellMode != none`），由外壳通过新的 `QCopyShellScope` InheritedWidget 注入，页面内仍可用 `QCopyStyleProfile.of(context).showsRail` 判断。
- host 判断**只**用于 480–640 空隙带（区分手机与桌面窄窗），实现走现有 `desktop_providers.dart` 的 host 常量（`kHostIsWindows` 同款模式），新增 `isDesktopHostProvider`；其余全部宽度驱动，不违背 style guide §11 的「宽度驱动布局」原则。
- `main.dart:35` 默认窗口 480×320 → 改为 `Size(1180, 760)`，保证桌面启动即落在 desktop 档（否则用户永远看不到外壳）。

**状态管理**：全程沿用 Riverpod。新增 provider 一律 `StateProvider`/`NotifierProvider`，与 `fileListNotifierProvider` 等现有模式一致；不引新框架。

**气泡宽度**（P0-3）：`bubbleMaxWidth` 从常量升级为 `QCopyStyleProfile` 的宽度派生 getter（公式对齐预览 HTML `.bub{max-width:min(600px,72%)}`）：

```dart
double get bubbleMaxWidth {
  final rel = width * 0.72;
  if (rel < QCopyCompactDimens.bubbleMaxWidth) return QCopyCompactDimens.bubbleMaxWidth; // 280，窄窗/移动回落
  return rel.clamp(0, 600); // 宽屏 560–600（surface ≥ 778 时到 600 上限）
}
```

`qcopy_item_row.dart:441,461` 改读 `style.bubbleMaxWidth`（该组件本就在 `QCopyStyleScope` 内，scope 的 LayoutBuilder 量到的就是右栏 surface 宽——rail 占掉的宽度天然被扣除）。

**上下文菜单/工作表**（P0-6）：动作集从 `assistant_page.dart:809-888` 抽成共享模型 + 共享展示层：
- `ClipItemAction` 枚举（open/shareNearby/download/togglePin/copyText/delete）+ `clipItemActionsFor(ClipItemType, {canShareNearby})` 纯函数生成动作序列——与现有弹窗的 if 分支一一对应（严格一致，AC17）。
- `showClipItemMenu(...)`：桌面 host → `showMenu`（光标处，带快捷键列）；Android/平板 → `showModalBottomSheet` + 「取消」项。判断方式 = `isDesktopHostProvider`（指针/触屏语义），与宽度断点解耦。
- `ClipItemActionHandlers` 回调集合由各页面注入（assistant / files / 汇总面板三处复用）。

**文件页表格 + 预览窗**（P0-5）：`file_list_page.dart` 重构为 `QCopyStyleScope.fluent` + 自绘表格（不用 DataTable，保持 fluent 发丝线行 + 3px 选中条 + hover wash，直接用 `QCopyStyleProfile` 既有 token）。预览窗为**同一 scaffold 内的窗格**，非路由：
- 新增 `filePreviewSelectionProvider`（StateProvider<String?>，存 dedupHash）。
- 桌面档（`QCopyAdaptiveDensity.wide`）：`AnimatedSwitcher` 内 Row[list flex 5 | preview flex 5]，同时表格 `columns` 集合去掉「类型」「来源」（AC14 推挤+收列）。
- 平板档（regular）：`Stack` + 64% 宽右滑面板 + `Colors.black38` 遮罩（scrim 点击关闭）。
- 「下载中 N」从 AppBar 移入页面头部副标题（`128 · 下载中 2`，复用现有 downloadStatesProvider）。

**Ctrl+K 汇总面板**（P0-4）：**保留**现有「history 路由 + WindowIntent + alwaysOnTop + blur 即 hide」全链路（`window_shell.dart`、`main.dart:130-141` 一行不改），只把 `history_popup_page.dart` 的内容替换为屏幕级面板：
- 尺寸：占满窗口宽、高度 = 窗高 58%（平板档 64%），`Align(bottomCenter)` + 上滑入动画（复用现有 `_enterController` 模式，260ms `QCopyMotion.easeOut`，尊重 reduce-motion）。
- 「屏幕级浮层」的 OS 语义由既有机制承担：热键唤起时 `WindowIntentShell._revealWindow()` 显示+聚焦窗口并 `setAlwaysOnTop(true)`，失焦 `windowManager.hide()`（AC8/AC9 免费获得）。
- 唤起时窗口几何：`WindowIntentShell` 对 popup 类 intent 先保存当前窗口尺寸 → `setSize(kPanelStageSize(1080×760))` + `center()`，关闭（onClose）时恢复。小窗 380×480 的固定尺寸常量废弃。
- 键盘语义保留并扩展：现有 ↑↓/Enter/Esc/⌘⌫/⌘P 基础上，横向卡片流改为 ←→ 移动、Enter 粘贴、Ctrl+Enter 转发（`sendToHub` 语义=交给中枢，**非定向发送**）、Del 删除；类型 tabs = 全部/文本/图片/文件/收藏/新建片段（复用 `filterAll/Text/Image/File` + 新增 2 个 key；**无「链接」项**，`ClipType` 不动）。
- 分组「置顶 → 今天 · N 条」沿用 `clipHistoryNotifierProvider` 的 pinnedItems/recentItems 结构，卡片流横向滚动、卡片撑满面板高（AC11）。

**聊天上传条**（P0-7）：`assistant_input_bar.dart` 原地改造——「+」IconButton 换成常驻「文件」按钮（`file_picker.pickMultiple`，图片经字节判断分流到既有 `onSendImages`），发送 IconButton 换成主按钮「上传」（`FilledButton`，brand #2563EB）。草稿回填、离线 queued snackbar、pick 即发送语义全部保留。hint 改为「输入或粘贴，Enter 上传到中枢」（新增 arb key）。

**视觉 token**（预览 HTML CSS 变量 → 现有体系映射）：

| HTML 变量 | 现有归宿 |
| --- | --- |
| `--accent #2563EB / --accentText #1D4ED8` | `QCopyColors.brandLight/Dark`（已有，不新增） |
| `--ok/--rc/--dgr` 三态 | `QCopyColors.statusOnline/Reconnecting/Offline`（`qcopy_ui_tokens.dart:42-57`，已有） |
| `--line/--line2` | `QCopyColors.borderSubtleLight/Dark`、`borderStrongLight/Dark`（已有） |
| `--surface/--surface2/--surface3` | `bgSurface*`、`surfaceContainerLow/High`（已有） |
| `--accentSoft #E7EEFD`、`--accentWash rgba(37,99,235,.07)`、`--scrim rgba(12,17,24,.42)`、`--doc/--img/--arc/--oth` | **新增** `QCopyColors.accentSoftLight/Dark`、`QCopyAlpha.wash=0.07`、`QCopyColors.scrimLight/Dark`；文件四色已有 `fileTypeDocument/Image/Archive` |
| rail 236/212/72、搜索框高 34、navIt 高 36、选中条 3px、圆角 8/10、字号 13.5/12.5/11.5/10.5、mono 11 | **新增** `QCopyShellDimens`（`qcopy_ui_tokens.dart` 内）；选中条复用 `profile.selectionIndicatorWidth=3`；地址/哈希用 `QCopyTypography.monoFontFamily`（JetBrains Mono 已打包） |

不引入任何渐变卡片；强调色仅 `#2563EB` 一支。

### 3. 新增与改造边界（一句话总纲）

> **新增 = 外壳 + 共享菜单 + 表格/预览 + 汇总面板四组文件；改造 = 断点解析、气泡宽度、输入条、路由观察者、窗口默认尺寸五个既有文件；不动 = 路由栈结构、同步内核、usecases、image_viewer、pairing 流程、设置页。**

---

## 4. 文件列表

### 新增文件（相对 `apps/qcopy_app/`）

| 路径 | 职责 |
| --- | --- |
| `lib/core/shell/shell_mode.dart` | `QCopyShellMode` 枚举（none/iconRail/tablet/desktop）+ 按宽度与 host 解析的 `resolveShellMode()`；三个档位阈值常量 |
| `lib/core/shell/shell_scaffold.dart` | `QCopyDesktopShell`：builder 层插入点；LayoutBuilder + `isDesktopHostProvider` 解析 mode，none 直通 child，否则 Row[rail, divider, Expanded(child)]；挂 `QCopyShellScope` |
| `lib/core/shell/shell_nav_rail.dart` | 左导航栏：品牌行（logo+QCopy+三态状态点，复用 `ConnectionStatusDot` 色值）、顶置搜索框（`Ctrl K` 角标）、聊天/文件 tab（计数 + 3px 选中条）、贴底设置 tab；iconRail 档折叠为 72px 图标 |
| `lib/core/shell/shell_pairing_card.dart` | 配对信息卡：中枢名称与状态、中枢地址、信任指纹（前 8 字节，mono 字体）、校验结果、终端数；数据接 `loadedSessionConfigProvider`/`fingerprintStoreProvider` |
| `lib/core/shell/shell_sync_status.dart` | P1-2 贴底同步状态行：状态点 + 「同步已开启 · N 在线 M 离线」，数据来自 `liveConnectionStatusProvider` |
| `lib/core/shell/shell_scope.dart` | `QCopyShellScope` InheritedWidget：向子树注入 `QCopyShellMode`，供 `showsRail` 与页面判断桌面/平板行为 |
| `lib/presentation/shared/widgets/clip_item_actions.dart` | `ClipItemAction` 枚举 + `clipItemActionsFor()` 纯函数（按 ClipType 生成动作序列，与现有弹窗严格一致）+ `ClipItemActionHandlers` 回调集合 |
| `lib/presentation/shared/widgets/qcopy_context_menu.dart` | `showClipItemMenu()`：桌面 host=光标处 `showMenu`（快捷键列），Android=底部工作表 + 取消项；渲染 `clipItemActionsFor` 结果 |
| `lib/features/files/widgets/file_table.dart` | 文件页表格：名称/类型/大小/来源/时间列，置顶与「敏感 · 不上传」标记，hover wash + 3px 选中条；平板档隐去「类型」列；桌面预览打开时隐去「类型」「来源」 |
| `lib/features/files/widgets/file_preview_pane.dart` | 文件预览窗格：预览图、元信息（来源/时间/类型/大小/路径/哈希一致性/保留策略）、动作（打开/下载/隔空分享/删除）；桌面右半推挤、平板 64% 覆盖 + 遮罩两种宿主形态 |
| `lib/features/history/summary/summary_panel_page.dart` | 替代 `history_popup_page.dart` 的屏幕级面板：底部上滑 58%（平板 64%）、顶栏搜索+类型 tabs+终端筛选、失焦收起（沿用 blur→hide） |
| `lib/features/history/summary/summary_card.dart` | 汇总卡片：类型色带 + 预览（文本≤5 行/图片缩略图带尺寸/文件大图标带大小与状态）+ 底部来源终端与时间；选中态高亮 |
| `lib/features/history/summary/summary_panel_state.dart` | 面板 UI 状态：类型 tab、终端筛选、横向选中索引（←→），复用 `clipHistoryNotifierProvider` 数据 |

### 修改文件（相对 `apps/qcopy_app/`）

| 路径 | 改动 |
| --- | --- |
| `lib/core/router/app.dart` | 156-161 行断点逻辑接入 `resolveShellMode()`；`builder` 中包 `QCopyDesktopShell`；`ShellRouteTracker` 升级为 `ChangeNotifier`（notifyListeners） |
| `lib/core/theme/qcopy_style_profile.dart` | 新增 `bubbleMaxWidth` 派生 getter；`showsRail` 改读 `QCopyShellScope`；新增 rail 宽度/`shellMode` 派生属性 |
| `lib/core/theme/qcopy_ui_tokens.dart` | 新增 `QCopyShellDimens`（236/212/72、navIt 36、搜索框 34、面板高比例 0.58/0.64、预览占比 0.5/0.64）与 `accentSoft/scrim` 色、`QCopyAlpha.wash` |
| `lib/presentation/shared/widgets/qcopy_item_row.dart` | 441/461 行 `bubbleMaxWidth` 改读 `QCopyStyleProfile.of(context).bubbleMaxWidth` |
| `lib/features/assistant/assistant_page.dart` | 809-888 行 `_openMenu` 改调 `showClipItemMenu`（动作集不变，删除本地 ListTile 列表） |
| `lib/features/assistant/widgets/assistant_input_bar.dart` | 「+」弹层 → 常驻上传条（文件按钮 + 输入域 + 上传主按钮）；hint 换新 key |
| `lib/features/files/file_list_page.dart` | 单列 → 头部（标题+副标题下载计数+搜索/筛选）+ `FileTable`/`FilePreviewPane` 组合；AppBar「下载中 N」移入副标题；新增 `filePreviewSelectionProvider`（置于 `file_list_providers.dart`） |
| `lib/features/history/popup/history_popup_page.dart` | 保留类与路由挂接但整体瘦身为对 `SummaryPanelPage` 的包装（onClose/onCopied 回调透传）；380×480 常量废弃 |
| `lib/core/router/window_shell.dart` | popup 类 intent：保存当前窗口尺寸 → `setSize(1080×760)+center()`；路由关闭后恢复原尺寸 |
| `lib/main.dart` | 默认窗口 480×320 → 1180×760（35 行）；blur→hide 逻辑不动 |
| `lib/core/di/platform_providers.dart` | 新增 `isDesktopHostProvider`（Platform.isWindows‖isMacOS，启动期常量） |
| `lib/l10n/app_zh.arb` / `app_en.arb` | 新增 key：`shellTabChat/Files/Settings`、`shellSearchPlaceholder`、`syncStatusLine(n,m)`、`uploadBarHint`、`uploadBarAction`、`uploadBarFile`、`panelTabFavorite`、`panelTabNewSnippet`、`panelForwardHint`、`filePreviewXxx` 系列、`contextMenuShortcut(…)` 等；**禁用词校验**（跨网/云同步/发送到设备） |
| `test/`（对应既有页面测试） | rail 切换、断点矩阵、气泡宽度、菜单动作集、面板键盘、表格列随档位变化等新用例；`assistant_sheet_send_file` 等 key 变更同步 |

---

## 5. 数据结构与接口（类图）

```mermaid
classDiagram
    %% ===== 路由与外壳层 =====
    class QCopyApp {
        +build(ctx, ref) Widget
        -$buildApp(desktop, ref) MaterialApp
    }
    class ShellRouteTracker {
        <<ChangeNotifier>>
        +topRouteName String?
        +didPush(route, prev) void
        +didPop(route, prev) void
        +notifyListeners() void
    }
    class QCopyDesktopShell {
        -_mode QCopyShellMode
        +build(ctx) Widget
    }
    class ShellNavRail {
        +width double
        +selected ShellTab?
        +onSelect(ShellTab) void
        +chatCount int
        +fileCount int
    }
    class ShellPairingCard {
        +hubName String
        +hubAddress String
        +fingerprint8 String
        +verifyResult VerifyState
        +terminalCount int?
    }
    class ShellSyncStatus {
        +onlineN int
        +offlineN int
    }
    class QCopyShellMode {
        <<enumeration>>
        none
        iconRail
        tablet
        desktop
    }
    class QCopyShellScope {
        <<InheritedWidget>>
        +mode QCopyShellMode
        +maybeOf(ctx) QCopyShellScope?
    }
    class ShellTab {
        <<enumeration>>
        chat
        files
        settings
    }

    QCopyApp *-- ShellRouteTracker : navigatorObservers
    QCopyApp --> QCopyDesktopShell : builder 包裹 Navigator
    QCopyDesktopShell *-- ShellNavRail : mode != none
    QCopyDesktopShell *-- QCopyShellScope : 注入子树
    ShellNavRail --> ShellPairingCard : 五件套④
    ShellNavRail --> ShellSyncStatus : 五件套⑤
    ShellNavRail --> ShellTab : 选中项
    QCopyDesktopShell ..> QCopyShellMode : resolveShellMode(width, host)
    ShellNavRail ..> ShellRouteTracker : AnimatedBuilder 监听选中态

    %% ===== 主题与 token =====
    class QCopyStyleProfile {
        <<ThemeExtension>>
        +family QCopyStyleFamily
        +width double
        +density QCopyAdaptiveDensity
        +showsRail bool
        +bubbleMaxWidth double «派生: clamp(0.72w, 280, 600)»
        +selectionIndicatorWidth double
    }
    class QCopyShellDimens {
        <<abstract final>>
        railDesktopWidth = 236
        railTabletWidth = 212
        railIconWidth = 72
        panelHeightRatio = 0.58
        panelHeightRatioTablet = 0.64
        previewPushRatio = 0.5
        previewCoverRatio = 0.64
        panelStageSize = 1080x760
    }
    QCopyStyleProfile ..> QCopyShellScope : showsRail 读取
    QCopyStyleProfile ..> QCopyShellDimens : 尺寸来源

    %% ===== 共享上下文菜单 =====
    class ClipItemAction {
        <<enumeration>>
        open
        shareNearby
        download
        togglePin
        copyText
        delete
    }
    class ClipItemActionHandlers {
        +onOpen(RecentItem) Future
        +onShareNearby(RecentItem) Future
        +onDownload(RecentItem) Future
        +onTogglePin(RecentItem) Future
        +onCopyText(RecentItem) void
        +onDelete(RecentItem) Future
    }
    class QCopyContextMenu {
        +showClipItemMenu(ctx, item, handlers, l10n) Future
        -_actions List~ClipItemAction~
    }
    QCopyContextMenu ..> ClipItemAction : clipItemActionsFor(type, canShare)
    QCopyContextMenu --> ClipItemActionHandlers : 执行回调
    QCopyContextMenu ..> isDesktopHostProvider : 菜单/工作表分流

    %% ===== 聊天页 =====
    class AssistantPage {
        -$openMenu(l10n, item) «改调 showClipItemMenu»
        -$downloadThenSaveAs(item) «注入 handlers»
        -$shareItem(item) «注入 handlers»
    }
    class AssistantInputBar {
        +onSend(String) «Enter 上传到中枢»
        +onSendImages(List~PickedFile~)
        +onSendFiles(List~PickedFile~)
        -$pickFiles() «「文件」按钮»
    }
    AssistantPage ..> QCopyContextMenu : 右键/长按
    AssistantPage --> ClipItemActionHandlers : 提供

    %% ===== 文件页 =====
    class FileListPage {
        +selectedHash StateProvider~String?~
        -$openPreview(item) «桌面推挤/平板覆盖»
    }
    class FileTable {
        +columns List~FileColumn~
        +onRowTap(RecentItem) void
        +onRowSecondaryTap(item, offset) void
    }
    class FilePreviewPane {
        +item RecentItem
        +onClose() void
        +hostMode push|cover
    }
    FileListPage *-- FileTable
    FileListPage *-- FilePreviewPane
    FileTable ..> QCopyContextMenu : 右键
    FileTable ..> ClipItemActionHandlers : 注入

    %% ===== Ctrl+K 汇总面板 =====
    class SummaryPanelPage {
        +onClose() void
        +onCopied() void
        -$onKey(event) «←→/Enter/Ctrl+Enter/Del/Esc»
        -$heightRatio() 0.58/0.64
    }
    class SummaryCard {
        +item RecentItem
        +selected bool
        -_typeBandColor() «fileKind 三色»
    }
    class SummaryPanelState {
        +typeTab PanelTab
        +terminalFilter String?
        +cursor int
    }
    class WindowIntentShell {
        -$onIntent(intent) «popup: 存尺寸→1080x760→恢复»
    }
    SummaryPanelPage *-- SummaryCard : 横向卡片流
    SummaryPanelPage --> SummaryPanelState : 本页 UI 态
    SummaryPanelPage ..> clipHistoryNotifierProvider : selectAndCopy/togglePin/delete
    SummaryPanelPage ..> QCopyContextMenu : 右键卡片
    WindowIntentShell ..> SummaryPanelPage : pushNamed(Routes.history)
    QCopyApp *-- WindowIntentShell : builder 链
```

**关键 provider 清单**（全部 Riverpod，命名沿用现有约定）：

| Provider | 类型 | 归属文件 |
| --- | --- | --- |
| `isDesktopHostProvider` | `Provider<bool>` | `core/di/platform_providers.dart`（新增） |
| `shellTabFromRouteProvider` | 派生函数（tracker.topRouteName → ShellTab?） | `core/shell/shell_mode.dart`（新增） |
| `filePreviewSelectionProvider` | `StateProvider<String?>` | `features/files/file_list_providers.dart`（新增） |
| `summaryPanelStateProvider` | `NotifierProvider<SummaryPanelController, SummaryPanelState>` | `features/history/summary/summary_panel_state.dart`（新增） |
| `chatCountProvider` / `fileCountProvider` | 派生自 `assistantNotifierProvider` / `fileListNotifierProvider` | `core/shell/shell_nav_rail.dart`（新增） |
| `clipHistoryNotifierProvider` 等 | **不动** | `history_popup_providers.dart` |

---

## 6. 程序调用流程（时序图）

### 6.1 Ctrl+K 唤起汇总面板（含键盘操作全链路）

```mermaid
sequenceDiagram
    actor User
    participant OS as OS 热键(hotkey_manager)
    participant HK as hotkeyMountProvider<br/>(desktop_providers.dart)
    participant Bus as windowIntentBus
    participant WIS as WindowIntentShell
    participant WM as windowManager
    participant Nav as Navigator(扁平栈)
    participant SPP as SummaryPanelPage
    participant CN as clipHistoryNotifierProvider
    participant Sync as MobileSyncSession

    User->>OS: 按 Ctrl+K（任意前台应用）
    OS->>HK: 回调（Ctrl+K 已注册）
    HK->>Bus: add(WindowIntent(Routes.history, popup))
    Bus->>WIS: stream 事件
    WIS->>WM: show() + focus()
    WIS->>WM: setSize(1080x760) + center()（保存原尺寸）
    WIS->>WM: setAlwaysOnTop(true)
    WIS->>Nav: pushNamed('/history')
    Nav->>SPP: 挂载（复用 HistoryPopupPage 包装）
    SPP->>CN: 读 pinnedItems + recentItems
    SPP-->>User: 底部上滑 58%（平板 64%），聚焦搜索框
    User->>SPP: ← / → 移动卡片选中
    User->>SPP: 输入即筛选 → CN.setQuery()
    User->>SPP: Enter
    SPP->>CN: selectAndCopy(item)
    CN->>Sync: 写剪贴板/记录已用
    SPP-->>User: onCopied → onClose
    SPP->>WIS: pop 路由完成
    WIS->>WM: setAlwaysOnTop(false) + setSize(恢复原尺寸)
    Note over WIS,WM: 失焦路径：onWindowBlur(main.dart:130-141)<br/>检测栈顶 == Routes.history → windowManager.hide()
    User->>SPP: Del / Ctrl+Enter
    SPP->>CN: delete(item) / 转发（交中枢，非定向发送）
```

### 6.2 点文件开预览窗（桌面推挤 / 平板覆盖）

```mermaid
sequenceDiagram
    actor User
    participant FT as FileTable
    participant FLP as FileListPage
    participant Sel as filePreviewSelectionProvider
    participant FPP as FilePreviewPane
    participant DL as fileListNotifierProvider
    participant Menu as showClipItemMenu

    User->>FT: 点击文件行
    FT->>FLP: onRowTap(item)
    FLP->>Sel: state = item.dedupHash
    FLP->>FLP: LayoutBuilder 量右栏宽 + QCopyStyleProfile.density

    alt 桌面档（density == wide）
        FLP->>FPP: AnimatedSwitcher 滑入右半（flex 5:5 推挤）
        FLP->>FT: columns 集合移除「类型」「来源」列
        FPP-->>User: 预览图 + 元信息 + 动作（打开/下载/隔空分享/删除）
    else 平板档（density == regular）
        FLP->>FPP: Stack 顶层右滑 64% + scrim 遮罩
        FPP-->>User: 覆盖式预览（点遮罩关闭）
    end

    User->>FPP: 下载
    FPP->>DL: startDownload(hash) → 完成后 saveFileAs
    User->>FT: 右键行
    FT->>Menu: showClipItemMenu(光标处)
    Menu-->>User: 打开/隔空分享/下载/取消置顶/删除（动作集与聊天页一致）
    User->>FPP: 关闭
    FPP->>Sel: state = null
    FLP->>FT: 列恢复；桌面侧预览格收回
```

---

## Part B · 任务分解

### 7. 依赖包列表

**无需新增第三方包。** 全部能力已在 `pubspec.yaml`：`window_manager ^0.4.3`（窗口几何/alwaysOnTop）、`hotkey_manager ^0.2.3`（Ctrl+K）、`flutter_smart_dialog ^4.9.8`（如需页面内浮层备用）、`photo_view ^0.15.0`（图片查看器不动）、`file_picker ^8.1.7`（上传条选文件）、`flutter_riverpod ^2.6.1`。`flutter_lints ^5.0.0` 为唯一 dev 依赖新增面（测试用例随任务补充，不加新框架）。

### 8. 任务列表（按依赖序，共 5 个）

> 粒度原则：每个任务 = 一批可一次性实现并自测通过的相关文件；T01 为基础设施，其余仅依赖 T01（T05 另依赖 T02/T03 产出）。

---

**T01 · 外壳基础设施：断点升级 + 两栏骨架 + 窗口初始化** `P0`
- 涉及文件：
  - 新增 `lib/core/shell/shell_mode.dart`、`lib/core/shell/shell_scope.dart`、`lib/core/shell/shell_scaffold.dart`、`lib/core/shell/shell_nav_rail.dart`
  - 修改 `lib/core/router/app.dart`（断点解析 + builder 包壳 + ShellRouteTracker→ChangeNotifier）
  - 修改 `lib/core/theme/qcopy_style_profile.dart`（showsRail 接 scope、shellMode 派生）
  - 修改 `lib/core/theme/qcopy_ui_tokens.dart`（QCopyShellDimens + accentSoft/scrim/wash）
  - 修改 `lib/core/di/platform_providers.dart`（isDesktopHostProvider）
  - 修改 `lib/main.dart`（默认窗口 1180×760）
  - 修改 `lib/l10n/app_zh.arb`、`app_en.arb`（shellTab*/shellSearchPlaceholder 等）
- 验收锚点：AC1（236/212 五件套中的①②③⑤）、AC2（3px 选中条 + 切 tab）、AC4（跨断点切布局而非切密度）、AC5（<480 与手机 480–640 零回归）
- 依赖：无
- 优先级：P0

**T02 · 气泡宽度派生 + token 映射校准** `P0`
- 涉及文件：
  - 修改 `lib/core/theme/qcopy_style_profile.dart`（bubbleMaxWidth getter：clamp(0.72w, 280, 600)）
  - 修改 `lib/presentation/shared/widgets/qcopy_item_row.dart`（441/461 行改读 profile）
  - 新增 `test/presentation/shared/qcopy_item_row_bubble_test.dart`（宽度矩阵用例）
- 验收锚点：AC6、AC7
- 依赖：T01（需要 shell scope 量到右栏 surface 宽）
- 优先级：P0

**T03 · 共享上下文菜单 + 聊天页上传条改造** `P0`
- 涉及文件：
  - 新增 `lib/presentation/shared/widgets/clip_item_actions.dart`、`lib/presentation/shared/widgets/qcopy_context_menu.dart`
  - 修改 `lib/features/assistant/assistant_page.dart`（809-888 行改调共享菜单，动作集严格一致）
  - 修改 `lib/features/assistant/widgets/assistant_input_bar.dart`（+ 弹层 → 常驻上传条）
  - 修改 `lib/l10n/app_zh.arb`、`app_en.arb`（uploadBar*/contextMenuShortcut*）
  - 新增 `test/presentation/shared/clip_item_actions_test.dart`
- 验收锚点：AC17、AC18、AC19、AC20、AC21
- 依赖：T01
- 优先级：P0

**T04 · 文件页表格 + 预览窗（推挤/覆盖）** `P0`
- 涉及文件：
  - 新增 `lib/features/files/widgets/file_table.dart`、`lib/features/files/widgets/file_preview_pane.dart`
  - 修改 `lib/features/files/file_list_page.dart`（单列→头部+表格+预览组合；下载中 N 移入副标题）
  - 修改 `lib/features/files/file_list_providers.dart`（filePreviewSelectionProvider）
  - 新增 `test/features/files/file_table_columns_test.dart`
- 验收锚点：AC13、AC14、AC15、AC16；P0-8 ①（点文件）③（右键，复用 T03 菜单）
- 依赖：T01、T03（共享菜单）
- 优先级：P0

**T05 · Ctrl+K 汇总面板 + 配对信息卡/同步行 + 集成收口** `P0/P1`
- 涉及文件：
  - 新增 `lib/features/history/summary/summary_panel_page.dart`、`lib/features/history/summary/summary_card.dart`、`lib/features/history/summary/summary_panel_state.dart`
  - 修改 `lib/features/history/popup/history_popup_page.dart`（瘦身为包装，380×480 常量废弃）
  - 修改 `lib/core/router/window_shell.dart`（popup intent 存/恢复窗口尺寸）
  - 新增 `lib/core/shell/shell_pairing_card.dart`、`lib/core/shell/shell_sync_status.dart`（P1-2）
  - 修改 `lib/core/shell/shell_nav_rail.dart`（iconRail 档 P1-1 收缩 + 搜索框接 P1-3 面板入口，复用 assistant 搜索 SmartDialog）
  - 修改 `lib/l10n/app_zh.arb`、`app_en.arb`（panel*/syncStatusLine）
  - 新增 `test/features/history/summary/summary_panel_keyboard_test.dart`
- 验收锚点：AC8–AC12、AC3（配对卡真实数据）、AC22（点图片走现有 image_viewer，回归验证）、P1-1/P1-2/P1-3
- 依赖：T01、T02（卡片流用气泡/色带 token）、T03（卡片右键菜单）
- 优先级：P0（面板/配对卡）+ P1（icon 档/搜索面板/同步行）

### 任务依赖图

```mermaid
graph TD
    T01["T01 外壳基础设施<br/>断点切布局 + 两栏骨架"] --> T02["T02 气泡宽度派生"]
    T01 --> T03["T03 共享上下文菜单<br/>+ 聊天上传条"]
    T01 --> T04["T04 文件页表格 + 预览窗"]
    T03 --> T04
    T01 --> T05["T05 Ctrl+K 汇总面板<br/>+ 配对卡/同步行 + 收口"]
    T02 --> T05
    T03 --> T05
    T04 -.-> T05
```

---

## 9. 共享知识（跨文件约定）

1. **状态管理**：一律 Riverpod；页面本地 UI 态用 `setState`（现有惯例），跨页共享态才建 provider；`AsyncValue.valueOrNull` 降级惯例（session seam 未加载时渲染离线态而非抛错）必须保持。
2. **颜色 token**：所有新色值进 `QCopyColors`（Light/Dark 成对）+ 在 `QCopyTheme._buildTheme` 显式接线到 ColorScheme 角色；**禁止组件内写 HEX**（AC-T25-3）。预览 HTML 变量映射见 §2 末表；强调色只有 `#2563EB`，暗色 accent 用 HTML 的 `#2E6BE6` 修正值进 `brandDark` 评估（映射表已注明）。
3. **文案来源**：一律 `AppLocalizations`（ARB），无字面量（AC-T25-4）。新 key 命名沿用域前缀：`shell*`（外壳）、`panel*`（汇总面板）、`uploadBar*`（上传条）、`filePreview*`（预览窗）、`contextMenu*`。名词「中枢」，动作「隔空分享/复制到剪贴板」复用现有 key；**禁用词**：发送到设备、跨网、云同步——代码评审 checklist 项。
4. **桌面/平板行为判断**：两层——① 外壳档位（`QCopyShellMode`，宽度 + `isDesktopHostProvider`，只影响 480–640 空隙带）；② 菜单形态（指针/触屏，`isDesktopHostProvider`）。**组件内禁止出现 `Platform.isX` 分支**，全部经 provider/Profile 派生。平板/桌面预览窗推挤 vs 覆盖用 `QCopyStyleProfile.density`（wide=推挤，regular=覆盖）。
5. **枚举不变**：`ClipType`（text/image/file_small/file_large，UI 筛选 全部/文本/图片/文件）、`FileClipKind` 四色、连接三态色值取 `QCopyTheme.statusColor`。任何地方不得出现「链接」类型。
6. **键盘焦点**：面板/预览窗内 `Focus(autofocus) + onKeyEvent`（照抄 `history_popup_page.dart:179-232` 模式）；所有动效尊重 `MediaQuery.disableAnimationsOf`（P2-1 reduce-motion）。
7. **路由约定**：新 surface 一律复用扁平栈 + `Routes` 常量；tab 切换用 `pushNamedAndRemoveUntil(r, (r) => r.isFirst)`；不要绕过 `ShellRouteTracker`（#7 修复依赖它读栈顶）。
8. **测试 key**：改动交互的组件保留旧 `Key` 语义或同步更新（如 `assistant_sheet_send_file` → `assistant_upload_file_button`），QA 清单同步。

## 10. 待明确事项（均已有默认方案，不阻塞实现）

1. **中枢名称与终端数的数据源**：`SyncSessionConfig` 只有 host/port/deviceId，无「中枢名称」「终端在线数」字段。默认方案：名称缺省显示 host（mono 字体），终端数不可得时显示「—」；若后续中枢协议提供则直接接入 `ShellPairingCard`（provider 已隔离）。
2. **桌面窄窗 iconRail（P1-1）与平板档边界**：480–640 的空隙带按 host 区分（手机→无壳，桌面→72px 图标栏）；若 PM 认为桌面窄窗也应保持 212px，只需改 `resolveShellMode()` 一处。
3. **「新建片段」tab（P0-4 类型 tabs 之一）**：现有数据层无 snippet 概念，默认方案：tab 存在但为空态占位（与「收藏」=pinnedItems 对齐），不改 `ClipType`。
4. **上传条图片入口**：PRD 只规定「文件」按钮；默认方案 `pickMultiple` 统一接文件与图片，按字节类型分流到 `onSendImages`/`onSendFiles`，保持 pick 即发送。
5. **暗色 accent**：HTML 暗色 `--accent #2E6BE6` 与现有 `brandDark #2563EB` 不一致；默认方案维持 `#2563EB`（单一强调色约束），暗色差异走 `accentSoftDark` 承载，P2-2 校对时再议。
