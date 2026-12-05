# 收藏 · 设计规范（2026-12）

- 依据：`docs/design/desktop-ui-style-guide.md`（Clay Trust Desktop 统一风格）+ `apps/qcopy_app/lib/core/theme/qcopy_ui_tokens.dart`、`qcopy_style_profile.dart`、`qcopy_file_palette.dart`
- 角色：UI/UX 设计师
- 说明：收藏是既有界面上的概念收敛，**不引入任何新令牌**。本规范把 UI 角色要求的 10 节逐条指向现有出处，页面设计稿只引用这里的值。原流程在此处用 `ui-ux-pro-max` 生成设计系统；该 skill 在当前会话不可用，且本项目已有成文规范，生成新系统反而会制造第二套视觉语言，故改为引用。

---

## 1. 设计风格定义

沿用「Clay Trust Desktop」：发丝线、6–10px 圆角、单一强调色 `#2563EB`、hover wash、JetBrains Mono 承载文件名与数值。收藏只做「一个概念一个词一个图标一种色」，不改版式、不新建组件类型。

## 2. 色彩规范

| 用途 | 亮模式 | 暗模式 | 出处 |
| --- | --- | --- | --- |
| 主色 | `#2563EB` | 同 | 风格规范 §0 |
| **收藏类别色**（实心星标、选中态图标） | `#EA580C` | `#FB923C` | `QCopyFilePalette.archiveLight` / `archiveDark`（`forCategory(favorite)`） |
| 选中行 / 卡片底 | `#E7EEFD` | `#1E2A45` | `QCopyColors.accentSoftLight` / `accentSoftDark` |
| 危险色（删除） | 主题 `error` | 同 | 风格规范 §5.3 |

实心星标对白底估算约 3.6:1，满足非文本图形 3:1 的要求。文字一律用主题前景色，不用收藏类别色书写文字。

## 3. 字体规范

| 角色 | 桌面 | 紧凑（手机 / 平板） | 出处 |
| --- | --- | --- | --- |
| 空态标题 | `titleLg` 20 | `titleLg` 22 | `QCopyTypography` |
| 空态说明 | `bodySm` 12 | `bodySm` 13 | 同上 |
| 分组头 | `labelSmall` 大写灰（桌面）/ `titleSm`（移动分区） | 同左 | 风格规范 §7 |
| 菜单项 | `bodyMd` | `bodyMd` | 风格规范 §5.3 |
| 快捷键列 | `labelSmall` + `monoFontFamily` + `onSurfaceVariant` | — | `qcopy_context_menu.dart` `_MenuRow` |

## 4. 间距规范

4px 基准网格：`QCopySpacing.space1 = 4`、`space2 = 8`、`space3 = 12`、`space4 = 16`、`space5 = 20`、`space6 = 24`。空态纵向排布固定为「图标 → space4 → 标题 → space2 → 说明」。

## 5. 圆角规范

`QCopyRadius.xs = 4`（星标底板，如需）、`sm = 8`（按钮、行内动作的 InkWell）、`md = 10`（提示卡）、`lg = 12`（菜单）、`pill`（计数徽章）。

## 6. 阴影规范

沿用主题 `ColorScheme` 的 elevation 映射，收藏不新增阴影。右键菜单与底部工作表用 Material 弹层默认 elevation；Tooltip 用主题默认（桌面 3、移动 4）。

## 7. 组件规范

| 组件 | 规格 | 唯一实现 |
| --- | --- | --- |
| 行内收藏 / 取消收藏按钮 | 图标 `QCopyIconSize.md = 20`；命中区桌面 32、触屏 48；tooltip 必填；hover / 选中 / 已收藏时显示 | `QCopyTileActionButton` |
| 行溢出菜单（文件行） | `PopupMenuButton`，项高取 `QCopyStyleProfile.menuItemHeight` | `qcopy_item_row.dart` `_RowOverflowMenu` |
| 右键菜单 / 底部工作表 | 桌面 `showMenu` 带快捷键列；触屏 `showModalBottomSheet` + 取消项 | `showClipItemMenu` |
| 筛选菜单 | 单锚点 + 浮层，前置勾选标记；触屏行高 48 | `QCopyFilterMenu` |
| 分组头 | 桌面 `labelSmall` 大写灰；移动 `titleSm` | `QCopySectionHeader` |
| 空态 | 图标 48（`QCopyIconSize.xl`）`onSurfaceVariant` → space4 → `titleLg` → space2 → `bodySm` | `QCopyEmptyState` |
| 计数徽章 | pill、`labelSmall` 10.5、mono | `shell_file_categories.dart` `_CountBadge` |
| 星标标记 | 已收藏 `Icons.star` 实心、未收藏入口 `Icons.star_border`；尺寸随位置取 `xs = 12`（卡片角标、网格）/ `sm = 16`（表格名称列、预览窗菜单）/ `md = 20`（行内按钮） | 现有各处 |

## 8. 交互规范

| 交互 | 规则 |
| --- | --- |
| 触发收藏 | 桌面：右键菜单项、行内悬停按钮、预览窗菜单项、⌘K 卡片右键；触屏：长按 500ms（`QCopyMotion.longPress`）弹出底部工作表 |
| 触摸反馈 | 按压 InkWell 涟漪；桌面 hover 底色 `brandContainer` @ `overlayFaint` |
| 手势 | 无滑动、无拖拽；不与滚动冲突 |
| 状态切换 | 已收藏 / 未收藏、离线 / 在线、仅本机收藏——三者都**不禁用**收藏动作 |
| 命中区 | 触屏不小于 48 × 48，桌面不小于 32 × 32 |
| 键盘 | ⌘P / Ctrl+P 切换收藏（现状保留）；↑↓ ←→ 光标不变 |

## 9. 动画规范

| 令牌 | 值 | 用途 |
| --- | --- | --- |
| `QCopyMotion.fast` | 150ms，`easeOut Cubic(0.16, 1, 0.3, 1)` | 星标标记 cross-fade、按钮 hover、计数变化 |
| `QCopyMotion.normal` | 250ms，`easeInOut Cubic(0.65, 0, 0.35, 1)` | 弹层出入、底部工作表滑入 |
| `QCopyMotion.slow` | 400ms | 不使用（本次无大面积布局变化） |
| `QCopyMotion.staggerStep` | 40ms / 行，上限 8 行 | 仅既有列表入场，本次不改 |

所有动画尊重 `MediaQuery.disableAnimationsOf`：减弱动画时星标直接切换、弹层直接出现。不令牌化的时长沿用 500 / 1500 / 3000ms 三档。

## 10. 无障碍规范

- 触摸目标：触屏 48 × 48（`QCopyCompactDimens.touchTargetMin`），高于 44 × 44 的下限。
- 对比度：文字沿主题（≥ 4.5:1）；实心星标对白底约 3.6:1（非文本图形要求 3:1）。
- 读屏：已收藏条目的语义标签追加「已收藏」；仅本机收藏追加「仅本机收藏，不会同步到其他设备」。图标按钮都带 tooltip，同时作为读屏标签。
- 减弱动画：见 §9。
- 不裸靠颜色表达状态：星标是形状变化（空心 → 实心）叠加颜色，读屏另有文字。
