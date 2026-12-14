# QCopy 桌面端统一风格设计规范（Clay Trust Desktop）

> 范围：macOS/Windows 桌面窗口内渲染的全部界面 —— assistant（首页）、settings、
> pairing guide（5 步向导）、history 弹窗（380×480）、files 窗口（720×560）、revoked。
> 依据：对 `apps/qcopy_app/lib` 全部 UI 代码的逐文件审计（2026-10-16，feature/macos-desktop）。
> 令牌唯一来源：`lib/core/theme/qcopy_ui_tokens.dart`（下称「令牌文件」）。

---

## 0. 现状结论（先读这个）

**基础是好的**：令牌文件完整（明暗成对色板、4px 间距网格、6 级圆角、tone 语义词汇），
圆角 100% 令牌化，间距几乎无裸值，settings/guide 已建立组件词汇表
（`SettingsGroup/SettingsTile/SettingsValueChip`、`GuidePanel/GuideBanner/GuideActionBar`）。

**统一性缺口按严重度排序**：

| # | 问题 | 位置 |
|---|------|------|
| P1 | 主题用移动密度构建，桌面页面靠裸 `TextStyle(fontSize: QCopyTypography.*)` 自行覆盖，同一语义两套字号 | `qcopy_ui_tokens.dart:596-655` vs `file_empty_states.dart:147` |
| P1 | `ColorScheme` 只定义 9 个角色，`onSurfaceVariant` / `surfaceContainerHigh(Highest)` / `secondaryContainer` / `errorContainer` 落到 M3 基线**紫灰**默认值，不是中性灰 | `qcopy_ui_tokens.dart:458-469`；使用处 `assistant_page.dart:200`、`assistant_item_tile.dart:160,196`、`broadcast_toast.dart:116`、`missed_files_banner.dart:118`、`history_list_tile.dart:139`、`file_status_badge.dart:98` |
| P1 | 暗色模式对比度违例：主按钮前景写死 `Colors.white`，而主题已决策暗色 onBrand=`bgWindowDark`（白字在 #818CF8 上 <3:1） | `file_list_page.dart:549`、`file_list_tile.dart:438`、`pairing_step_indicator.dart:82-111` |
| P1 | 状态色绕过亮度分发，暗色模式用错色值 | `connection_status_strip.dart:67-79`（应走 `QCopyTheme.statusColor`） |
| P2 | 同语义组件两套实现：搜索框 ×3（assistant=radius sm vs history/files=pill）、筛选芯片 ×2（M3 FilterChip vs 自绘 pill）、空态/错误态 ×2、骨架屏 ×2、section header ×3、行瓦片 ×3、行内操作按钮 ×2 | 详见 §5 各组件条目 |
| P2 | 硬编码色：文件类型紫色 `0xFF7C3AED/0xFFA78BFA` 不在令牌中；danger/warning 重复定义 | `file_list_tile.dart:194-202` |
| P2 | 动效时长令牌（150/250/400）定义后几乎无人使用，实际散布 100/200/300/500/700/900/1000/1500/2000 | 全库 grep `Duration(milliseconds:` |
| P3 | alpha 漂移：11 种值（0.08/0.12/0.14/0.16/0.3/0.32/0.35/0.4/0.45/0.5/0.8），同一「tone 容器」语义有 4 种写法 | 令牌 0.10/0.18 vs `file_status_badge.dart:114-124`、`guide_frame.dart:160`、`fingerprint_warning_bar.dart:98` |
| P3 | 图标尺寸 12 种（12–64）无令牌 | 全库 `size:` |
| P3 | `elevation2Light(brightness)` 忽略参数，无暗色阴影 | `qcopy_ui_tokens.dart:280`、调用 `history_popup_page.dart:260` |
| P3 | 魔数：tile 高度写进滚动计算（56.0/72.0）、`fontSize: 20` | `history_popup_page.dart:225`、`file_list_page.dart:246`、`fingerprint_echo.dart:42`、`manual_pairing_page.dart:268` |

---

## 1. 令牌架构（三层）

```
Primitive  QCopyColors.*（明暗成对原始值，已存在，不动）
     ↓
Semantic   QCopyTone + qcopyToneColor/qcopyToneContainer（已存在）
           + ColorScheme 全角色映射（本规范新增，见 §2）
           + QCopyTheme.statusColor()（已存在，必须走这里）
     ↓
Component  卡片配方 / 瓦片规格 / 按钮体系 / 徽章 / 横幅（§5）
```

**铁律（沿用令牌文件 AC-T25-3）**：widget 代码禁止出现 `Color(0x…)`、`Colors.white/black`、
裸 `TextStyle(fontSize: …)`、裸 `Duration(milliseconds: …)`、裸 `BorderRadius.circular(数字)`。
需要新值时先进令牌文件，再引用。

## 2. 主题层：补全 ColorScheme 映射（P1 修复）

在 `QCopyTheme._buildTheme` 的 `ColorScheme(...)` 中补齐全部角色，消灭 M3 紫灰默认值：

| ColorScheme 角色 | 映射到（light / dark） | 消费的现有违规点 |
|---|---|---|
| `onSurfaceVariant` | `fgSecondaryLight` / `fgSecondaryDark` | assistant 次级文本、tile 图标 |
| `surfaceContainerHighest` | `bgWindowLight` / `bgWindowDark` | 缩略图底、骨架、banner 底 |
| `surfaceContainerHigh` | `bgSurfaceElevatedLight` / `bgSurfaceElevatedDark` | toast 卡片 |
| `secondaryContainer` | `brandContainerLight` / `brandContainerDark` | 复制脉冲高亮 |
| `onSecondaryContainer` | `fgPrimaryLight` / `fgPrimaryDark` | — |
| `errorContainer` | `dangerContainerLight` / `dangerContainerDark` | 滑动删除底色 |
| `onErrorContainer` | `fgPrimaryLight` / `fgPrimaryDark` | — |
| `outline` / `outlineVariant` | `borderStrong*` / `borderSubtle*` | 分隔线、输入框边 |
| `onPrimary` | 保持现有 onBrand 决策（light=white，dark=`bgWindowDark`） | — |

补齐后，「中性灰文本」只有一条路径：`theme.colorScheme.onSurfaceVariant` ≡ `fgSecondary`。
组件代码统一从 `colorScheme` 取角色，不再直接引用 `QCopyColors.fg*Light/Dark` 三元表达式。

## 3. 主题层：桌面密度（P1 修复）

桌面窗口不是手机。新增桌面 ThemeData 分支（`QCopyTheme.desktopLight/desktopDark` 或按
brightness 参数化），与移动版唯一差别：

| 项 | 桌面值（`QCopyTypography` 已定义） | 移动值（Compact） |
|---|---|---|
| body-md 基线 | 14 / w400 / h1.5 | 16 |
| body-sm | 12 | 13 |
| title-lg / md / sm | 20 / 16 / 14 | 22 / 17 / 15 |
| display-sm | 24 | 26 |
| mono-md | 13 | 14 |
| caption | 11 | 12 |
| 按钮/图标最小命中区 | 32（桌面光标精度） | 48 |
| 列表瓦片高 | 56（紧凑列表）/ 64（带操作行） | 64 / 76 |

`main.dart` / `app.dart` 按平台选择主题分支；桌面页面删除所有
`fontSize: QCopyTypography.*` / `QCopyTypographyCompact.*` 覆盖，直接用 textTheme 语义槽。
（`QCopyCompactDimens` 仅移动分支引用；桌面尺寸常量进 `QCopyDesktopDimens`：tile 高度、
chip 高 28、搜索框高 32、弹窗尺寸已有常量沿用。）

## 4. 颜色使用规则

1. **连接状态三色**：一律 `QCopyTheme.statusColor(state, brightness)`；禁止直接引用
   `statusOnlineLight` 等常量（修 `connection_status_strip.dart:67-79`）。
2. **tone 表面**（横幅、状态卡、徽章）：一律 `qcopyToneColor` + `qcopyToneContainer`；
   修 `missed_files_banner.dart`（现自拼 warning+surfaceContainerHighest）。
3. **alpha 只允许令牌值**，新增进令牌文件（建议收敛为 5 个）：

   | 令牌 | 值 | 用途 |
   |---|---|---|
   | `overlayFaint` | 0.08 | tone 容器底（light）/ hover 底 |
   | `overlaySoft` | 0.12 | tone 容器底（dark）、进度条轨道 |
   | `overlayBorder` | 0.32 | tone 容器边框 |
   | `overlayStrong` | 0.45 | 危险操作边框强调 |
   | `accentDim` | 0.40 | 已完成步骤/弱强调 |
4. **文件类型色**进令牌文件（新增 §2.4 mime 分类色），删除 `file_list_tile.dart:194-202`
   的硬编码：document→danger、archive→warning、image→**新增 `mimeImageLight=#7C3AED /
   mimeImageDark=#A78BFA`**（保持现有观感）、other→fgSecondary。
5. **QR 取景框等相机叠加层**是唯一允许 `Colors.white/black` 的例外（物理相机画面无主题）。

## 5. 组件规范矩阵

统一后每类组件**只允许一个实现**，桌面/移动差异用参数表达，禁止 per-page 私有副本。

### 5.1 表面与卡片

| 属性 | 卡片（Card / GuidePanel / SettingsGroup） | 弹层（history 弹窗 / toast / dialog） |
|---|---|---|
| 背景 | `colorScheme.surface` | `colorScheme.surfaceContainerHigh` |
| 圆角 | `QCopyRadius.lg` (12) | `QCopyRadius.lg` (12) |
| 边框 | 1px `borderSubtle` | 无 |
| 阴影 | elevation1（补暗色） | elevation2（**补暗色变体**）/ elevation3 |
| 内边距 | space4（dense=space3） | space4 |
| 选中/强调底 | `qcopyToneContainer(tone)` | — |

**修复**：`QCopyElevation.elevation2Light()` 更名为 `elevation2(brightness)` 并补暗色
`rgba(0,0,0,0.5)`；history 弹窗调用点同步改。

### 5.2 列表瓦片（三个列表统一为一套规格）

| 项 | 规则 |
|---|---|
| 高度 | history=56、files=64（有进度/错误行时 +12）、assistant 移动=64/76（Compact 令牌） |
| 结构 | `[leading 24-28] space3 [两行文本] space2 [徽章/操作]`，水平内边距 space4 |
| 主行 | 文件名/URI→`titleSm`（文件名额外 mono 字族 + w500）；其余预览→`bodyMd` |
| 次行 | `bodySm` + `onSurfaceVariant`，`·` 分隔的 size/mime/time/source |
| 选中 | 底=`brandContainer`，左缘 3px 品牌竖条（history 保留 md 圆角；files 全宽行同样加圆角或统一去圆角——**取统一：有边距的圆角容器**） |
| hover（桌面） | 底=`brandContainer` @ overlayFaint |
| 行内操作 | hover/选中/钉住时显示；图标钮 18px glyph、命中 32、tooltip 必填 |
| 进度条 | 高 3，`primary` @ overlaySoft 轨道，`QCopyMotion.normal` + `easeOut` 平滑 |

**收敛对象**：`HistoryListTile` / `FileListTile` / `AssistantItemTile` 抽公共
`QCopyListTile`（或共享子组件：`_TypeIcon`、行内按钮、两行文本体）；
滚动定位的 56.0/72.0 魔数改读尺寸常量。

### 5.3 按钮体系

| 变体 | 底 | 前景 | 边 | 用途 |
|---|---|---|---|---|
| Primary | `colorScheme.primary` | `colorScheme.onPrimary`（**禁写 Colors.white**，修 `file_list_page.dart:549`、`file_list_tile.dart:438`） | 无 | 每屏最多一个：打开/继续/重试 |
| Ghost / tonal | `primary` @ overlayFaint | `colorScheme.primary` | 无 | 次动作：下载/取消/重试 |
| Outlined | 透明 | `onSurface` | `borderStrong` | 抽屉次 CTA、清除筛选 |
| Text | 透明 | `colorScheme.primary` | 无 | 对话框取消、行内链接动作 |
| Danger | `qcopyToneColor(danger)` | `onPrimary`（暗色=bgWindow） | 无 | 重新配对（保留 settings 现做法） |
| 行内图标钮 | 透明 | `fgTertiary` | 无 | 钉住/删除，glyph 18，命中 32 |

高度：桌面表单/引导主按钮 40；弹层内 32–36；命中区下限 32。
圆角一律 `QCopyRadius.sm`。防抖窗口统一 500ms（已有事实标准）。

### 5.4 徽章与芯片

| 组件 | 规格 | 收敛对象 |
|---|---|---|
| 状态徽章（下载生命周期） | pill 圆角、1px 边框 @ overlayBorder、`labelSmall`、可选 12px 前置图标；映射 notDownloaded=中性透明、queued=中性+surface、downloading=brand+brandContainer、downloaded=success、failed=danger | `FileStatusBadge`（已达标，作为唯一实现） |
| 筛选芯片 | **统一为自绘 pill**（files 版）：h28、padding h-space3/v-space1、选中=primary 底+onPrimary 字，未选=surface 底+subtle 边；assistant 的 M3 `FilterChip` 移除 | 修 `assistant_filter_chips.dart` |
| 数值芯片（mono 值） | `SettingsValueChip` 唯一实现：bgWindow 底、sm 圆角、mono w600、tabularFigures、字距 0.5 | 沿用 |

### 5.5 搜索框（唯一实现）

pill 圆角（files/history 版已达标）：`isDense` + contentPadding h-space3/v-space2、
prefix search 18px、有内容时 suffix 清除钮、边框 enabled=`dividerColor`→focused=`primary` 2px。
`assistant_search_bar.dart` 的 radius sm 版本删除，改用共享 `QCopySearchField`。

### 5.6 横幅 / 提示条

统一 `GuideBanner` 为全 app 横幅实现（tone + icon + message + detail + action）：
tone 容器底、md 圆角、边框 @ overlayBorder、图标 20、正文 bodySmall w500、
辅助 labelSmall。收敛：`missed_files_banner`（改 tone=warning）、`fingerprint_warning_bar`
（改 tone=danger，保留其 liveRegion 语义与防抖）。

### 5.7 空态 / 加载 / 错误 / 离线条（四件套唯一实现）

| 状态 | 规格 |
|---|---|
| 空态 | 图标 48 `onSurfaceVariant` → space4 → 标题 `titleLg` → space2 → 说明 `bodySm` `onSurfaceVariant` |
| 无结果 | 图标 48 → space3 → 文案 `bodyMd` → 操作 OutlinedButton |
| 错误 | 图标 48 `error` → space3 → 文案 `bodyMd` → space3 → ElevatedButton 重试 |
| 骨架屏 | 行高与真实瓦片一致；形状 xs 圆角（缩略图 md）；颜色 `surfaceContainerHighest`；40%–80% 透明度脉冲；`shimmer=1000ms` 循环；reduce-motion 静态 |
| 离线条 | offline 状态色 @ overlayFaint 底 + 顶部 1px 分隔线，图标 16 + `labelSmall`（`QCopyOfflineBar` 唯一实现） |

收敛：`file_empty_states.dart` 裸 TextStyle 全部改 textTheme；三套骨架并为一套参数化实现。

### 5.8 连接状态

状态条（assistant 顶部）与状态卡（settings）共用 tone 映射：online→success、
reconnecting/needsPairing→warning、offline→danger；色点 8px + 图标 16 + `titleSm` 文案；
文案恒 `onSurface`（tone 只上色点/图标，保证 4.5:1 —— settings 卡已达标，strip 照抄）。
strip 修亮度分发 bug（§4.1）。

### 5.9 反馈

| 场景 | 实现 |
|---|---|
| 操作回执 | SnackBar（floating，主题已配），删除类必须带 Undo，3s |
| 前台轻提示 | `BroadcastToast`（右下角卡片，surfaceContainerHigh，1.5s，可关） |
| 发送进度 | `SnackBarShareFeedback`（进度长驻→终态替换） |
| 危险确认 | AlertDialog + tone=danger 图标与确认钮（settings 已达标，全 app 复用此模式） |

### 5.10 图标尺寸令牌（新增）

收敛 12 种裸值到 6 个：`iconXs=12`（徽章内）、`iconSm=16`（行内/分组标题）、
`iconMd=20`（横幅/瓦片操作）、`iconLg=24`（瓦片 leading）、`iconXl=48`（空态）、
`iconHero=72`（结果屏，已有 `resultGlyphSize`）。允许的过渡值仅 14/18 并入就近档位
（14→iconSm 或保留为 badge 专用，二选一后删另者）。

## 6. 动效规范

| 令牌 | 值 | 用途（现状违规映射） |
|---|---|---|
| `fast` | 150ms | 芯片切换、hover、徽章 cross-fade（现 100/200ms → 收敛到 150） |
| `normal` | 250ms | 页面/弹窗入场、进度条平滑、容器过渡（现 200/300ms → 收敛） |
| `slow` | 400ms | 大面积布局变化 |
| `shimmer`（新增） | 1000ms | 骨架循环 |
| `copyPulse`（新增） | 700ms | 复制脉冲回落 |
| `stagger`（新增） | 40ms/行，cap 8 | 列表入场级联 |

**不令牌化的 Duration**（功能性窗口，保留具名常量）：防抖 500、toast 1500、
SnackBar 3s、debounce 200、各类 throttle —— 但数值统一为 200/500/1500/3000 四档。
曲线一律 `QCopyMotion.easeOut`（入场）/`easeInOut`（状态切换）。
所有动画必须尊重 `MediaQuery.disableAnimationsOf`（现有代码已普遍做到，保持）。

**例外（AC 锁定）**：设置页主题切换过渡保持 200ms（AC-T36-4 明文钉死，
`kThemeTransitionDuration` 具名常量）；QR 取景框扫描线 2000ms 为相机功能循环。

## 7. 版式规则

- **行文层级**：页标题=AppBar `titleLarge`；分区标题=`titleSm` w600（列表 section header
  收敛到 `labelSmall` 大写灰——files/history 已是此式，assistant 的 titleSm 版改齐）；
  面板标题=`titleSm`；正文=`bodyMd`；辅助=`bodySm`；注脚/时间戳=`labelSmall`+`fgTertiary`。
- **mono 的场合**：文件名、host:port、指纹、设备 ID、数字值 —— `monoFontFamily` +
  `FontFeature.tabularFigures()`，字重 w500-w600。
- **双行省略**：主行/次行一律 `maxLines:1 + ellipsis`。
- **密文对齐**：键值行 label 左 / value 右（settings `_FactRow` 为基准）。

## 8. 无障碍与桌面交互（沿现状固化为规则）

- tone 永远配图标或文字，不裸靠颜色（guide/settings 已达标）。
- 进度导轨发布 `Semantics` 文案并 `excludeSemantics` 折叠子项（step_indicator 已达标）。
- 列表键盘导航四件套：↑↓ 移动、Enter 主操作、⌘P 钉、⌘⌫ 删、Esc 关闭/清搜索
  —— history 与 files 已实现，新列表照抄；⌘ 判定统一
  `isMetaPressed || isControlPressed`（修 `history_popup_page.dart:202-213` 的
  运算符优先级写法，加括号）。
- 桌面 hover 必须有视觉反馈（brandContainer @ overlayFaint）；触摸设备无此要求。
- 最小命中区 32（桌面）。

## 9. 整改清单（可直接执行的顺序）

1. **令牌文件**：补 `mimeImage*` 色、5 档 alpha、icon 尺寸、`shimmer/copyPulse/stagger`、
   `QCopyDesktopDimens`；elevation2 补暗色。
2. **主题**：ColorScheme 补全角色映射；新增桌面密度分支并按平台接线。
3. **P1 修复**：`connection_status_strip` 状态色、三处 `Colors.white` 前景、
   `file_list_tile` 硬编码 mime 色。
4. **组件收敛**（每项一个 PR）：`QCopySearchField`、统一筛选芯片、`GuideBanner` 收编两个
   banner、空态四件套共享化、列表瓦片抽公共子件、删除三份 `_SectionHeader` 副本。
5. **清扫**：`fontSize:` 覆盖改 textTheme、Duration 收敛、alpha 收敛、
   `fingerprint_echo.dart:42` / `manual_pairing_page.dart:268` 的 `fontSize: 20`、
   `history_popup_page.dart:202-213` 括号。

每步跑 `flutter analyze` + `flutter test`（现有 100+ widget 测试锁行为）。

---

## 11. 一套代码 + 自适应（最终架构，2026-10-16 二次纠偏）

§9/§10 完成后仍遗留一个根本问题：**各端各留一套界面**（移动 assistant、桌面
history 弹窗、桌面 files 三套列表；移动 QR 引导与桌面 5 步引导两套向导）。
本节覆盖 §3 的“按平台切主题”表述，作为最终结论。

### 11.1 三条硬规则

1. **一个界面只有一棵 widget 树。** 同一页面在手机上和在最大化窗口里必须是同一
   份代码；差异只能来自**可用宽度**（`LayoutBuilder` 断点），不能来自
   `Platform.isX`。仓库里 UI 层允许存在的平台分支只有能力型差异：
   移动端摄像头（QR 扫码，见 §11.4 遗留③）、桌面“开机自启/最小化到托盘”设置
   分组、系统托盘与全局热键。
2. **风格族属于界面，不属于平台。** `QCopyStyleFamily` 只有两档，手机端同样适用：
   - `fluent`（Windows-Fluent 派生）＝聊天与列表族界面：assistant（聊天）、
     clip history、file list；
   - `macos`（Apple 派生）＝配置与引导族界面：settings、pairing guide、revoked。
   页面根部一次声明：`QCopyStyleScope.fluent(child: …)` /
   `QCopyStyleScope.macos(child: …)`；其内部 `LayoutBuilder` 把宽度交给档位。
3. **组件只有一套实现，形状由档位给。** `QCopySearchField` /
   `QCopyFilterMenu` / `QCopySectionHeader` / `QCopyBanner` /
   `qcopy_state_views` / `qcopy_tile_parts` 全部通过
   `QCopyStyleProfile.of(context)` 读数；禁止在组件里写 `if (平台)` 或再复制一份
   私有实现。

### 11.2 档位给什么

`QCopyStyleProfile` 由 `(family, width)` 解析，界面代码只读名字：

| 类别 | 成员 | fluent | macos |
|---|---|---|---|
| 形状 | `rowRadius` / `cardRadius` / `controlRadius` / `menuRadius` / `searchRadius` / `bubbleRadius` | 6 / 8 / 6 / 8 / 6 / 8 | 8 / 10 / 7 / 6 / 8 / 12 |
| 选中 | `rowSelectedAlpha` / `selectionIndicatorWidth` / `rowHoverAlpha` | 0.10 / 3px / 0.05 | 0.14 / 无 / 0.06 |
| 描边 | `cardStrokeAlpha` / `listSeparatorInset` / `sectionHeaderSize` | 0.06 / 16 / 12 | 0.12 / 48 / 11 |
| 宽度派生 | `density` | compact `<480`、regular `<640`、wide `≥640` | 同 |
| 尺寸 | `rowHeight` | 40 / 44 / 44 | 36 / 40 / 44 |
| | `controlHeight` | 40 / 32 / 32 | 40 / 28 / 28 |
| | `menuItemHeight` | 44 / 32 / 32 | 44 / 24 / 24 |
| | `gutter` / `contentMaxWidth` / `touchTarget` | 16·20·24 / ∞·560·720 / 48·32·32 | 同 |
| 结构 | `showsRail`（是否并排导航栏） | 仅 wide | 仅 wide |

主题层仍保留 `desktopLightTheme/desktopDarkTheme`（正文 14 vs 16、命中区
32 vs 48）——那是**排版密度**，不是界面分叉；族内所有平台共用同一角色映射。

### 11.3 配置/引导族版式（2026-12-12 设置页重设计修订）

**pairing guide —— `guide_frame.dart` 一套词汇表（2026-10-16 定稿，未变）。**

**settings —— 壳内吸顶锚点分区单列（2026-12-12 方案 B，用户选定）。**

```
┌──────────────────────────────────────────────┐
│ rail（全局导航，不动）│ ⓘ 指纹警告条（自隐藏）   │
│                      │ 设置 + 即时生效说明       │
│                      │ [●连接] [偏好] [桌面] [关于]│ ← 吸顶锚点条
│                      ├──────────────────────────┤
│                      │ 「连接」分区头 + 合并卡     │  分区 = SettingsSection
│                      │   状态带/地址/指纹/重配对   │  (icon 色块头 + 14 圆角卡)
│                      │ 「偏好」通知/主题/语言      │  连接分区 = ConnectionSection
│                      │ （Android）桌面小组件      │  自持分区（防双头包装）
│                      │ 「桌面」（仅桌面）          │
│                      │ 「关于」                  │
└──────────────────────────────────────────────┘
```

- **单树多端**：差异只来自宽度断点（shell mode 是带宽信号）与能力分叉（桌面
  分区、Android 小组件分区），无 `Platform.isX` 版式分叉。移动端 AppBar 保留，
  锚点条在 AppBar 之下；iconRail 窄档（480–639）chip 收窄为图标+Tooltip。
- **锚点条**（`SettingsAnchorBar`）：pill chip（图标+文字）、选中
  `accentSoft` 底 + `brand` 前景、连接 chip 三态状态点；点击
  `ensureVisible` 250ms easeOut（reduce-motion 瞬时），scroll spy 节流
  100ms / 视口 25% 阈值（可降级仅点击高亮）。
- **密度**（`QCopySettingsDimens` 新 token）：桌面档行高 44、控件盒 28
  （`SettingsControlBox`），compact 档行高 56 保 48dp 触控；卡圆角 14；
  锚点状态点 7（`anchorStatusDotSize`）、分区头色块 30（`sectionGlyphBlock`）
  ——这两个值在组件内不得再有裸拷贝（issue #175 AC-F1）。卡内其余既有裸
  尺寸（圆点 10、加载圈 16、自定义输入宽 72、胶囊最小高 28、卡圆角 14）
  尚未提升 token，待后续单独处理。
- **块型行**：带控件组的行（同步限制：预设胶囊 + 自定义输入）走
  `SettingsTile` 的 `child` 槽——标题 + 规则文案作 subtitle，控件组用
  `Wrap` 防窄带溢出；不得用裸 `Padding` 块或原生 `SwitchListTile` 凑行
  （issue #175 AC-F2）。
- **状态带**（`ConnectionSection`）：首行「● 状态词 ｜ 等宽地址」、动作行
  「探测反馈 ｜ 测试连接 + 立即重试」——放得下时同排、左右贴边；放不下时
  `OverflowBar` 整体换行（反馈 / 地址独占一行保持可读），两颗按钮仅在无法
  同排时上下叠放。不得用 Flexible 把反馈挤到截断（520 档英文实测只剩
  4 个字符），也不得让不可压缩的地址把状态词挤成逐字断行（issue #175
  AC-F3）。
- **信息架构**：连接（ConnectionSection 合并卡：三态状态带 + 全页唯一地址
  输入位 + 指纹 + 重配对/开始配对双策略）/ 偏好 / 桌面 / 关于；旧
  `SettingsGroup` 组头随拍平退役——legacy 组卡组件转行片段，语义零搬运。
- **信息冗余铁律**：中枢地址全页只出现一次输入位；示例地址不做 subtitle
  （AS-3 重影行教训）。

**历史否决记录（勿再尝试）**：
1. `SettingsPaneChrome` + 源列表侧栏的"macOS workspace"拆页版（2026-10 否决：
   拆页丢瞬时态）；
2. 卡片头折叠区版（2026-10 否决）；
3. 独立设置窗口版（2026-12-12 否决：桌面设置页是壳 rail 右侧内容分页，不是
   独立窗口——首轮设计稿因此返工）；
4. 壳内双栏 master-detail（2026-12-12 落选：与壳 rail 叠加三层导航过重）；
   落选稿存 `docs/design/previews/qcopy-settings-{A,C}-*.html`。

**pairing guide —— `guide_frame.dart` 一套词汇表。**
页面结构＝标题行（`_GuideTitleBar`，品牌方块＋向导名，替代通用 AppBar）→ **命名分段
进度轨** → `PageView`（discovery / hostInput / fingerprint / handshake，滑动禁用，
状态机驱动）→ 窗口级 `GuideActionBar`（页面持有，步骤不各自画按钮，保证 CTA 位置与
高度恒定）。

顶部进度轨是 `PairingStepIndicator` 的**分段轨**，不是圆圈式 stepper：宽窗
（≥`QCopyGuideDimens.railCompactBreakpoint`＝520）四段步骤名一次排开，每段
`图标 + 标签 + 4px 下划线轨`，已完成段打勾并降透明度、当前段加粗着色、未到达段用
fgTertiary；窄窗收成一行「图标 + 当前段名 + n/m」＋一条 `AnimatedFractionallySizedBox`
进度线。进度不只靠颜色表达，且整条轨对外只报一条
`pairingGuideStepAnnouncement` 朗读。

步骤内容只允许用 `GuideStepBody`（标题+引导语+滚动区）、`GuidePanel`（带
`_PanelBadge` 的分组卡，可带 `trailing` 动作）、`GuideFactRow`、`GuideFieldLabel`；
着色消息一律走全局 `QCopyBanner`。既有版式里这些细节都属于"样式"，不得替换成简化版：
discovery 扫描中是**骨架三行 + 呼吸动画 + 入场错峰**、命中中枢是 44px 缩略方块卡；
hostInput 两个字段都带 `GuideFieldLabel` 提示行与**粘贴按钮**、Enter 提交、地址支持
粘贴 URL 抽取 host:port；fingerprint 是**四个 4-hex 方块 + 复制按钮 + 分隔线 + 地址
fact 行**，匹配/不匹配在**动作条**上（不在步骤里放单选钮）。

宽度在向导里只影响三处：内容封顶 `maxContentWidth`、进度轨的
`railCompactBreakpoint`、动作条的 `actionStackBreakpoint`（以下改整宽堆叠）——
不存在按平台分叉的第二棵树。

**聊天/列表族（fluent）** —— assistant、history 弹窗、files 三面的搜索框、筛选
菜单、行选中/hover、两行文本、空态四件套共用同一实现；气泡圆角等形状读
`bubbleRadius`，行读 `rowHeight`。移动端既有行规格（64/76）由
`QCopyCompactDimens` 显式保留，不被档位悄悄压扁。

### 11.4 收敛进度与遗留（2026-10-16 收尾，行已合并）

已收敛（三面共用同一实现，形状由档位区分）：**列表行**（`QCopyItemRow`：内容格
只有一份——文本预览、图片预览+降级占位、文件卡片+进度/状态；排版分 `list` 与
`bubble(mine/other)` 两个变体；行高统一走档位，56/64 固定值退役）、搜索框、
筛选控件（`QCopyFilterMenu`）、section 头、行选中/hover 装饰、两行文本体、
行内动作按钮、空态四件套与骨架、横幅；**配对向导只剩一套**（`/pairing/guide`，
移动端与桌面同树——被 76b66dd「两端入口合一」孤立的 scan-first 页
`pairing_page.dart`、手动回退页 `manual_pairing_page.dart` 及其
`pairing_state/pairing_providers/widgets/{scan_frame,fingerprint_echo,
pairing_step_indicator}` 与对应测试已删除，`pairingEntryRoute()` 平台分叉与
`Routes.pairing`/`Routes.pairingManual` 常量一并移除，四个调用点直接用
`Routes.pairingGuide`）；裸 hex / 裸字号 / 裸动效时长 / 裸图标尺寸在 features 与
presentation 层清零。

仍遗留（按影响排序）：

1. **移动端相机能力缺位**：统一后的向导没有扫码入口。旧 QR 载荷
   （`qcopy://pair?…pairing_id=<uuid>&totp_secret=…`）不带 8 位 Crockford 配对码，
   因此扫不进 `PAIR_BY_CODE` 向导；等中枢把新码放进 QR，再把相机做成向导
   hostInput 步的能力插槽（`qrScannerProvider`/`MobileQrScanner` 平台层保留未删）。
   同时 `domain/usecases/pair_via_qr.dart` 的 `MobilePairingFlow`（旧 QR/TOTP
   协议）现在只有自己的单测在引用，没有 UI 接入。
2. **窗口外壳各写一份**：history 弹窗（380×480 + 入场动画 + 阴影）与 files 窗口
   （720×560 + AppBar + 底部状态条）没有共同的“桌面浮窗/窗口骨架”组件。
3. **局部实现未收敛**：files 行内溢出菜单虽已并入 `menuActions` 槽（渲染仍走
   手写 PopupMenu）、files loading 顶部 `LinearProgressIndicator`（测试依赖）、
   `assistant_input_bar` 与 `assistant_search_dialog` 的独立实现。
4. **相对时间未本地化**：history 用 `now/3m/2h`，files 用
   `just now / N min ago`，都没走 ARB（`fileListTime*` 键已存在但未统一使用）。


## 10. 整改落地记录（2026-10-16，第一轮）

> 本节记录第一轮“桌面端风格统一”。其中“按平台切密度主题”的做法已被上面 §11 的
> 最终架构取代：界面不再按平台分叉，只按宽度自适应。

§9 全部五步已实现，`flutter analyze` 对整改代码零警告、全量测试通过。要点与偏差：

**令牌层（§9.1）** — `qcopy_ui_tokens.dart` 新增：`QCopyColors.mimeImage*`、
`QCopyAlpha`（faint/soft/border/accentDim/strong/accentMuted 六档）、`QCopyIconSize`
（xs12/sm16/md20/lg24/xl48）、`QCopyMotion.shimmer/copyPulse/staggerStep/staggerMaxRows`、
`QCopyDesktopDimens`；`elevation2(brightness)` 补暗色并替换原 `elevation2Light`。

**主题层（§9.2）** — ColorScheme 补齐 10 个角色映射；`QCopyTheme` 增加
`desktopLightTheme/desktopDarkTheme`（桌面字号 + 32px 命中区 + 40px 按钮 +
shrinkWrap）；密度由 `desktopDensityProvider`（platform_providers，随
`debugDefaultTargetPlatformOverride` 可测）在 `app.dart` 接线。

**P1（§9.3）** — 状态条改走 `statusColor`；3 处 `Colors.white` 改 `onPrimary`
（QR 相机叠加层按 §4.5 豁免保留）；mime 色全部入令牌。

**组件收敛（§9.4）** — 新共享组件：`QCopySearchField`、`QCopyFilterChip`、
`QCopySectionHeader`、`QCopyBanner`（收编 GuideBanner/missed_files_banner/
fingerprint_warning_bar）、`QCopyStateViews`（空态/无结果/错误/离线条/骨架屏，
三套旧实现全部改为薄委托，公开类名保留以稳住测试）、`QCopyTileParts`
（`qcopyTileDecoration` / `QCopyTileActionButton` / `QCopyTileBody`）。
files 瓦片补 hover 与圆角容器（§5.2 统一决策落地）。

**清扫（§9.5）** — 裸 `TextStyle(fontSize:)` 清零（token 派生字号仅存于
移动页面的 `QCopyTypographyCompact.monoMd` 等，视为合规）；动效时长收敛；
alpha 六档；`history_popup_page` 键处理括号修复；图标尺寸入档。

**顺手修复的两个真 bug**：
1. `file_list_tile` 防抖 `Future.delayed` 改为可取消 `Timer` + dispose 清理
   （消除测试 "Timer is still pending" 不变量失败）。
2. `pairing_guide_page_test` 补 `secureTrustStoreProvider` 内存覆写——WIP 版
   `startHandshake` 新增的信任写入此前会把测试挂死在平台通道上 10 分钟超时
   （pre-existing，与本次整改无关，一并修掉）。
