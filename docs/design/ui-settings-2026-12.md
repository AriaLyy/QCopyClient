# 设置页UI设计（2026-12）

- 依据：`docs/design/prd-settings-2026-12.md`（PRD 确认门已过）+ `docs/design/intake-settings-2026-12.md`
- 视觉基础：`docs/design/previews/qcopy-settings-B-anchors.html`（方案 B，用户 2026-12-12 选定；HTML 稿即为视觉基准）
- 现有设计系统：`docs/design/desktop-ui-style-guide.md`（设计规范）+ `apps/qcopy_app/lib/core/theme/qcopy_ui_tokens.dart`（token 源）+ `qcopy_style_profile.dart`（档位）——本文档不重复定义，只做映射与设置专属拓展
- 状态：**UI 确认门已通过（2026-12-12）**。假设①（卡圆角统一 14，§11.3 修订时同步）/②（移动端 3 chip）/③（测试连接按钮两端分档）经用户逐条确认；假设④（延迟 pill 首帧不预留）与⑤（spy 阈值 25%，可降级）按推荐推进

---

## 0. 平台差异声明（如实适配，不编造）

同一棵 widget 树，差异只来自**宽度断点**（样式规范 §11.1），无 `Platform.isX` 版式分叉：

| 断点 | 壳 | 设置页形态 |
| --- | --- | --- |
| `<480`（手机） | 无壳（`QCopyShellMode.none`） | AppBar（标题「设置」+返回）→ **锚点条常驻**（AppBar 下独立条，PRD AS-6 已确认）→ 分区单列 |
| `480–639`（桌面窄窗） | iconRail 72px | 分页单列；**锚点条收窄为图标 chip**（文字省略，tooltip 补全） |
| `640–999` | tablet rail 212px | 分页顶部锚点区（图标+文字）→ 分区单列 |
| `≥1000` | desktop rail 236px | 同上，桌面密度档（行高 44 / 控件 28） |

能力差异（非版式）：桌面分区（自启/托盘/限制/快捷键）仅桌面 host 渲染；桌面小组件分区仅 Android；摄像头能力不涉及本页。

## 1. 设计令牌映射（不引入新色板；新增 4 个设置档位 token）

全部颜色/字体/间距/圆角/阴影/动效复用 `qcopy_ui_tokens.dart` 既有 token：

| 用途 | token |
| --- | --- |
| 页面底 / 卡片底 / 深底 | `bgWindow` / `bgSurface` / `bgWindowDark`（值芯片内衬） |
| 描边 / 行分隔 | `borderSubtle`（outlineVariant）；选中/hover 用 `accentWash`（α0.07） |
| 分区头图标底 | `accentSoft` + `brand` 图标色（方案 B 的 30px 圆角色块） |
| 状态带三态 | `statusOnline/Reconnecting/Offline`（§2.1 语义三色）+ 对应 wash（α0.08/0.12） |
| 危险行 | `danger` 文字 + `dangerWash` hover；确认对话照旧 `qcopyToneColor(danger)` |
| mono 值 | `monoFontFamily` w600 tabularFigures（沿用 SettingsValueChip 实现） |
| 键帽 | `surfaceContainer` 底 + `borderStrong` 下边 2px + mono 11px |
| 动效 | `QCopyMotion.fast 150ms / normal 250ms / easeOut Cubic(0.16,1,0.3,1)`；主题过渡钉死 200ms（AC-T36-4） |

**新增设置档位 token**（写入 `QCopySettingsDimens`，PRD AS-5 已按推荐确认）：

| token | 值 | 说明 |
| --- | --- | --- |
| `settingsRowHeightDesktop` | 44 | 桌面档行高（窄/中/宽共用） |
| `settingsControlHeightDesktop` | 28 | 桌面档控件（分段/开关/按钮）高 |
| `anchorChipHeight` | 30 | 锚点 chip 高（窄档图标 chip 同高，命中 ≥32 由 chip 内边距保证） |
| `sectionHeaderGap` | 24 | 分区之间的垂直间距（space6） |

移动档沿用 `QCopyCompactDimens`（48dp 触控、行高 ≥56）。禁止裸值。

## 2. 页面骨架

### 2.1 桌面（≥640，壳内分页）

```salt
@startsalt
{
  T
  settings page pane
  --
  { <b:设置> | 改动即时生效，没有保存按钮。 |
    [连接 ●] [偏好] [桌面] [关于] } /anchorbar sticky
  --
  {「连接」分区头(ico+title+副说明)
  {状态带: ●已连接 | 192.168.50.201:9443 | (延迟12ms) | (测试连接)}
  设备 ID          d-6b204fd7-0003    [copy]
  中枢地址         [192.168.50.201:9443] (Enter 保存)
  信任指纹(前8字节) 3f9ca1e7 b24d8c60 [copy]
  ⚠ 重新配对                                  >}
  --
  {「偏好」分区头 | 通知权限(已开启) / 主题(随系统|浅色|深色) / 界面语言(简体中文 >)} 
  --
  {「桌面」分区头 | 自启(开) / 托盘(开) / 同步上限(1|5|20|自定义) / 快捷键(Ctrl K)(Ctrl F)}
  --
  {「关于」分区头 | 版本 / 中枢版本}
}
@endsalt
```

结构：`Column[ 锚点区(固定) , ListView(分区×4) ]`，内容列 `maxWidth 680` 居中。锚点区 = 标题行（设置 + 即时生效说明）+ chip 行；窄档（480–639）标题行并入 rail 语义，只留图标 chip 行。

### 2.2 移动（<480，无壳）

```salt
@startsalt
{
  T
  AppBar: ‹ 设置
  --
  { [连接 ●] [偏好] [桌面] [关于] } /锚点条常驻 AppBar 下
  --
  {「连接」分区头
  {状态带: ●已连接 | 192.168.50.201:9443}
  设备 ID  d-6b204fd7-0003
  中枢地址 192.168.50.201:9443 · 点按编辑 >
  信任指纹  3f9ca1e7 b24d8c60   [copy]
  ⚠ 重新配对 >}
  --
  {「偏好」 | 通知权限(已开启) / 主题(随系统|浅色|深色) / 界面语言(简体中文 >)}
  --
  {「桌面小组件」(仅Android) | 组件样式(最近列表|混合)}
  --
  {「关于」 | 版本 / 中枢版本}
  (改动即时生效，没有保存按钮。)
}
@endsalt
```

移动「桌面」分区隐藏（能力差异）；锚点条同样 4 chip——「桌面」chip 在移动端**不渲染**（对应分区不存在），只显示 连接/偏好/关于 3 chip +（Android）不渲染桌面 chip。小组件分区不设 chip（低频）。

## 3. 锚点条组件（SettingsAnchorBar）

### 3.1 布局规格

- 容器：透明底（随 `bgWindow`），底部 1px `borderSubtle`；桌面在滚动区外常驻（不随滚动），移动在 AppBar 下常驻。
- chip：高 30，圆角 pill，内边距 14h；内容 = 16px 图标 + 12.5px w600 文字（窄档仅图标）；默认 `fgSecondary`，hover `accentWash`，**选中 `accentSoft` 底 + `brand` 文字**；连接 chip 尾部 7px 三态状态点。
- chip 间距 6；整条在窄档可横向滚动（`SingleChildScrollView` horizontal）。

### 3.2 状态规格

| 状态 | 表现 |
| --- | --- |
| 默认 / hover / 选中 | 见上；选中态同时是点击态目标（无按压停留色，滚动 spy 可覆盖点击高亮，PRD AS-4） |
| 连接状态点 | online `statusOnline` / reconnecting `statusReconnecting` / offline `statusOffline`，与状态带同源 provider，只此一处色点 |
| 窄档 | 图标 chip + `Tooltip` 补全文字；命中区 ≥32px（桌面触控下限） |

## 4. 连接分区（合并卡）

### 4.1 布局规格

- 分区头：30px 圆角 `accentSoft` 色块 + 16px `brand` 图标 + 15px w700 标题 + 右侧 11.5px `fgTertiary` 副说明（「状态 · 中枢 · 信任」）；下距 10。
- 卡：`bgSurface` + `borderSubtle` 描边 + elevation1，圆角 14（桌面）/ 14（移动）。
- **状态带**（卡首行，非独立卡）：高 48（桌面）/ 52（移动），`tone wash` 底（随三态换色）：11px 色点（外圈 wash 4px 光环）+ 14px w700 状态词 + mono 地址 + 右侧（桌面）延迟 pill + 「测试连接」主按钮。移动端测试连接入状态带右侧 pill 位，编辑地址以行内 chevron 承担。
- 行（状态带下方，`rowHeight` 档位值）：设备 ID（值+copy）→ 中枢地址（**唯一输入位**：label 行 + `OutlineInputBorder` 输入框，hint=「支持粘贴 URL 自动抽取 host:port，回车保存」）→ 信任指纹（值+copy）→ 重新配对（danger 行）或未配对「开始配对」。行分隔线左缩进 16。

### 4.2 状态规格

| 状态 | 状态带 |
| --- | --- |
| 已连接 | success tone；显示地址 + 延迟 pill（有上次探测时） |
| 重连中 | warning tone；状态词「重连中」；出现「重试连接」次级按钮 |
| 离线 | danger→灰 tone（`fgTertiary` 底 wash）；「重试连接」；地址位显示「未连接」占位 |
| 未配对 | 中性灰带；「本机需要重新配对」；卡内为「开始配对」入口（直入配对流） |
| 测试中 | 「测试中…」pill（不跳动，宽度预留）；成功=「连接成功 · 延迟 Nms」success pill；失败=原因 danger pill |

## 5. 偏好 / 桌面 / 关于 / 小组件分区

- **偏好**（一卡三行，已确认）：通知权限（值 pill + 去开启入口）→ 主题（`SegmentedButton<ThemeMode>` 三段，桌面档 28 高）→ 界面语言（值 chip + chevron，点按弹出选择单卡）。
- **桌面**（一卡多行，已确认；仅桌面）：自启（Switch）→ 关闭最小化到托盘（Switch，hint 随值切换）→ 文件同步上限（`1|5|20|自定义` choice chip 行）→ 唤起历史浮窗（kbd `Ctrl K` + chevron 录制）→ 搜索剪贴板（kbd `Ctrl F`）。
- **关于**：版本 / 中枢版本 两行值 chip。
- **桌面小组件**（仅 Android，移动端偏好之后）：组件样式（最近列表/混合 SegmentedButton）+ 手动添加兜底提示。

## 6. 交互说明（5 维度）

| 维度 | 说明 |
| --- | --- |
| 页面进入/退出 | 路由 `/settings` 不变；移动 push 进场（框架默认转场），桌面 rail 切换（pushNamedAndRemoveUntil）；无 PopScope 特殊处理（无未保存态，即时生效）；指纹警告条置顶自隐藏（既有组件，不改动位） |
| 触摸反馈 | 行 hover `accentWash`（桌面）/ InkWell splash（移动）；chip/按钮命中区：移动 ≥48dp、桌面 ≥32px；危险行 hover `dangerWash` |
| 手势操作 | 页面纵向滚动唯一手势；锚点条窄档横向滚动；无滑动删除/拖拽；锚点点击 = `Scrollable.ensureVisible` 对齐分区头顶部 |
| 状态切换 | 全部即时生效（无保存按钮）；开关/分段/choice chip 变更即写 provider；测试连接按钮测试中禁用；录制快捷键沿用既有对话流 |
| 表单 | 中枢地址输入：`TextInputType.url`，校验 host:port（既有逻辑），错误 `errorBorder` + 既有错误文案；Enter 提交（不改提交流程）；粘贴 URL 自动抽取 host:port 保留 |

## 7. UE 效果（5 状态）

| 状态 | UE 描述 |
| --- | --- |
| 骨架屏 | 首帧无骨架（设置页数据本地即时可得，连接状态 provider 常驻）；仅连接状态在首帧 unknown 时状态带显示「暂无法获取连接状态」中性灰带 |
| 空状态 | 未配对：状态带「本机需要重新配对」+ 卡内「开始配对」主入口；无历史数据概念 |
| 错误状态 | 测试连接失败=原因 pill（四种既有文案）；地址非法=输入框 errorBorder + 错误文案；指纹不一致=置顶警告条（既有） |
| 成功状态 | 测试成功=延迟 pill；指纹复制=「指纹已复制」snackbar（既有）；主题切换即时生效无 toast |
| 加载/禁用 | 测试中=按钮禁用 + 「测试中…」pill；录制快捷键对话沿用「等待按键…」 |

## 8. 动画规格

```
动画: 锚点跳转滚动
触发: 点击锚点 chip
类型: implicit（Scrollable.ensureVisible）
持续时间: 250ms（QCopyMotion.normal）
缓动曲线: QCopyMotion.easeOut Cubic(0.16, 1, 0.3, 1)
Flutter 实现: Scrollable.ensureVisible(context, duration: normal, curve: easeOut, alignment: 0)
减弱动画替代: duration: Duration.zero（瞬时跳转，reduce-motion 口径）
```

```
动画: 锚点选中高亮
触发: 点击 chip 或滚动 spy 判定分区切换
类型: implicit（AnimatedContainer）
持续时间: 150ms（QCopyMotion.fast）
缓动曲线: QCopyMotion.easeInOut
Flutter 实现: AnimatedContainer（底色 accentSoft↔透明）+ AnimatedDefaultTextStyle
减弱动画替代: 直接切色（无过渡）
```

```
动画: 状态带 tone 切换
触发: 连接状态 online/reconnecting/offline 变化
类型: implicit（AnimatedContainer）
持续时间: 150ms
缓动曲线: QCopyMotion.easeInOut
Flutter 实现: AnimatedContainer（wash 底色）+ AnimatedSwitcher（状态词/图标 150ms 淡切）
减弱动画替代: 状态词与色点直接切换
```

```
动画: 主题切换过渡
触发: 主题分段控件选择
类型: page-level AnimatedTheme（既有实现，不改）
持续时间: 200ms（AC-T36-4 钉死）
缓动曲线: QCopyMotion.easeInOut
Flutter 实现: AnimatedTheme（settings_page 既有）
减弱动画替代: Duration.zero（既有 disableAnimations 分支）
```

```
动画: 分区进场
触发: 首帧进入页面
类型: 无（不做 staggered 进场）
持续时间: 0
缓动曲线: —
Flutter 实现: 静态渲染
减弱动画替代: 本身即静态
```

## 9. 无障碍（PRD §4）

- 锚点 chip：`Semantics(selected:)` + 朗读「连接分区，已选中」；窄档图标 chip 有 tooltip 与语义标签。
- 分区头 = 语义标题（`Semantics(header:)`），锚点跳转后焦点落分区头。
- 危险行保留确认对话；色点永不单独承载语义（状态词并存）。
- 触控：移动 ≥48dp、桌面 ≥32px；对比度沿用 token 审计线（body ≥4.5:1、glyph ≥3:1），状态带 wash 底上文字仍走 `onSurface`（tone 只上点/图标/描边，与现状口径一致）。
- reduce-motion：滚动瞬时、高亮与 tone 直切、主题 0ms（全沿用 `MediaQuery.disableAnimationsOf`）。

## 10. 假设清单

- 假设: 分区卡圆角统一 14（介于 `lg 12` 与 `xl 16` 之间沿用预览稿观感），不新增圆角 token
  影响: 与样式规范「卡片=12」条目冲突，需在 §11.3 修订时一并定稿
  替代方案: 回落 `QCopyRadius.lg 12`
- 假设: 移动端锚点条只显示实际存在的分区（桌面 chip 隐藏），且小组件分区不设 chip
  影响: Android 上 chip 数为 3；若用户希望保持 4 chip 统一（桌面 chip 置灰），需改
  替代方案: 桌面 chip 移动端置灰禁用
- 假设: 滚动 spy 用「分区头顶部越过视口 25% 阈值」判定当前分区；架构阶段如判定抖动可改为「最近越过者」或降级仅点击高亮（PRD AS-4 允许）
  影响: AC-2 高亮跟随体验
  替代方案: 仅点击高亮
- 假设: 延迟 pill 只在有上次探测结果时显示（首帧不预留宽度），移动端测试结果以 pill 显示在状态带右端
  影响: 状态带宽度抖动
  替代方案: 固定预留 pill 位
- 假设: 桌面端测试连接按钮放状态带右端（主按钮样式），移动端不复用主按钮（密度原因，pill 化）
  影响: 两端状态带右端控件形态不同（同一组件档位实现）
  替代方案: 两端统一按钮
