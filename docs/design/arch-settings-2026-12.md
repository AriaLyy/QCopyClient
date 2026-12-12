# 设置页 · 客户端技术方案（2026-12）

- 依据：`docs/design/prd-settings-2026-12.md`（确认门已过）+ `docs/design/ui-settings-2026-12.md`（UI 门已过）
- 状态：**架构确认门已通过（2026-12-12）**。假设①（SettingsGroup 直接退役，无兼容壳）/②（串行批次，manual-retry 先合并进 master 再开 T-2）经用户确认；版本号 **1.5** → release 分支 `releases/20261212/1.5`
- 性质：**presentation 层重构**——不新增网络端点、不动 domain/data 层、不改任何设置项的功能行为

---

## 1. 目标与范围

按方案 B（壳内吸顶锚点条 + 四大分区）重构 `features/settings`：IA 归并（连接/偏好/桌面/关于 + Android 小组件）、锚点条（点击滚动 + scroll spy）、连接合并卡（状态带三态 + 重试衔接 + 冗余清理）、桌面密度与控件统一（44/28 新档位 token）、样式规范 §11.3 修订。

**不做**：壳 rail、domain/data 层、provider 语义变更（只消费）、新设置项、色板变更。

## 2. 总体形状：纯 UI 重排，契约面 = 既有 provider + l10n

无网络端点。对外契约变化只有两处：

1. **l10n**：`settingsHostHint` 值改为用途提示（「支持粘贴 URL 自动抽取 host:port，回车保存」，zh/en 同步）；新增分区副说明键（`settingsConnectionSubtitle` / `settingsPreferencesSubtitle` / `settingsDesktopSubtitle` / `settingsAboutSubtitle`）；新增地址提交提示键（`settingsAddressCommitHint`，可并入 hostHint 则不加）。重影行 = 删除 `hub_section.dart:150` 的 subtitle 用法，不新增键。
2. **组件词汇**：`widgets/settings` 下新增 `SettingsAnchorBar` / `SettingsSection`（升级自 `SettingsGroup`）/ `SettingsKbd`；`SettingsGroup` 名称退役、`SettingsTile` / `SettingsValueChip` 保留。

既有 provider 全部照旧消费：`settingsNotifierProvider`（主题/语言/自启/托盘/限制/热键/重配对）、连接状态 provider（三态）、探测 provider（测试连接三态）、manual-retry 的重试入口（离线态按钮调用，语义对齐该分支合并后的实现）。

## 3. 架构设计

### 3.1 分层与模块（Clean Architecture 映射）

```
apps/qcopy_app/lib/
├── core/theme/qcopy_ui_tokens.dart        # [改] QCopySettingsDimens +4 档位 token
├── features/settings/
│   ├── settings_page.dart                 # [重构] Column(锚点区, ListView) 四分区装配 + scroll spy
│   ├── widgets/
│   │   ├── settings_anchor_bar.dart       # [新] 锚点条（chip、状态点、窄档图标档）
│   │   ├── settings_section.dart          # [新] 分区头 + 卡（升级自 settings_tiles.dart 的 SettingsGroup）
│   │   ├── connection_section.dart        # [新] 连接合并卡（状态带 + 地址/指纹/重配对行）
│   │   ├── preferences_section.dart       # [新] 偏好一卡三行（通知/主题/语言）
│   │   ├── desktop_section.dart           # [新] 桌面一卡多行（自启/托盘/限制/热键）
│   │   ├── about_section.dart             # [改] 并入分区词汇
│   │   ├── widget_section.dart            # [改] 位置挪至偏好后（内容不变）
│   │   └── settings_tiles.dart            # [改] SettingsTile/SettingsValueChip 保留，SettingsGroup 移除
│   └── settings_providers.dart / settings_state.dart   # [不动]
└── l10n/app_zh.arb / app_en.arb           # [改] 见 §2
```

测试：`test/features/settings/`（既有）+ 新增 `settings_anchor_bar_test.dart`、`connection_section_test.dart`、`settings_page_structure_test.dart`（分区结构/锚点/冗余清理门控）。

### 3.2 关键机制

**页面骨架（单树）**：`settings_page.dart` = `Column[ _AnchorArea(固定), Expanded(ListView(分区…)) ]`。`_AnchorArea` 内部按宽度档渲染：`≥640` 显示标题行（设置 + 即时生效说明）+ 图文 chip 行；`<480` 仅 chip 行（标题由 AppBar 承载）；`480–639` 仅图标 chip 行。能力差异沿用现状（isMobileHost 通知分区→并入偏好；Android 小组件分区；桌面分区 isDesktop）。

**scroll spy（PRD AS-4 可降级）**：页面局部 `ValueNotifier<int>`（当前分区下标），滚动监听节流 ~100ms，判定 = 第一个「分区头顶部 ≤ 视口高度 25%」的分区（分区头持 `GlobalKey`；`ListView` 用带 `PageStorage` 的常规 controller）。点击 chip = `Scrollable.ensureVisible(分区头context, duration: normal, curve: easeOut, alignment: 0)` + 立即置 notifier。reduce-motion：`duration: Duration.zero`。若实现出现抖动/成本超标，降级为仅点击置位（架构阶段允许，已写入 PRD/UI 假设）。

**状态带三态**：`ConnectionStatusBand` 消费既有连接状态 provider + 探测 provider；tone 映射沿用 `connection_status_strip.dart` 的共享口径（online→success / reconnecting→warning / offline→中性灰）；`AnimatedContainer 150ms`。重试按钮调用 manual-retry 暴露的重试入口；该分支未合并前，工程批次依赖顺序保证其先合并（工程前置已由用户确认）。

**桌面密度**：`SettingsSection`/行/控件全部读 `QCopySettingsDimens` 新 token（44/28）或档位 profile，移动档沿用 `QCopyCompactDimens`（48dp）。禁止裸值（样式规范 §5.2/AC 铁律）。

### 3.3 错误处理

- 地址校验/测试连接四类失败文案：照旧（provider 已有）。
- spy/滚动：无异常路径；`ensureVisible` 对不存在分区（移动端桌面分区）不注册 chip，天然规避。
- manual-retry 未合并的编译期风险：T-3 依赖批次顺序（先合并 manual-retry 再开工 T-3）；若届时语义变化，按 PRD AS-7 口径以 master 实际语义为准。

### 3.4 架构图

组件图（模块 ≤3 层变更，1 张组件图 + 1 张时序图达标）：

```plantuml
@startuml
title 设置页重设计 · 组件图（presentation 层）
package "presentation / features/settings" {
  [settings_page\n(四分区装配 + scroll spy)] --> [settings_anchor_bar]
  [settings_page] --> [connection_section]
  [settings_page] --> [preferences_section]
  [settings_page] --> [desktop_section]
  [settings_page] --> [about_section]
  [settings_page] --> [widget_section]
  [connection_section] --> [connection_status_strip\n(tone 映射共享)]
  [settings_anchor_bar] --> [connection provider\n(三态色点)]
}
package "core/theme" {
  [qcopy_ui_tokens\n(QCopySettingsDimens +4)]
}
package "既有 providers（只消费，不修改）" {
  [settingsNotifierProvider]
  [连接状态 / 探测 / manual-retry]
}
[settings_page] --> [qcopy_ui_tokens]
[settings_anchor_bar] --> [qcopy_ui_tokens]
[connection_section] --> [settingsNotifierProvider]
[connection_section] --> [连接状态 / 探测 / manual-retry]
[preferences_section] --> [settingsNotifierProvider]
[desktop_section] --> [settingsNotifierProvider]
@enduml
```

时序图（锚点点击 + spy）：

```plantuml
@startuml
title 锚点点击与 scroll spy
actor 用户
participant "AnchorBar" as AB
participant "settings_page" as PG
participant "ListView 分区头" as SH

用户 -> AB : 点击「桌面」chip
AB -> PG : onSelected(index)
PG -> SH : Scrollable.ensureVisible(key, 250ms easeOut,\n reduce-motion→0ms)
PG -> PG : notifier.value = index（chip 高亮）
...用户滚动...
PG -> PG : 滚动监听（节流 100ms）
PG -> SH : 读取各分区头位置
PG -> PG : 首个「top ≤ 视口25%」的分区 → notifier.value
PG -> AB : chip 高亮跟随（150ms AnimatedContainer）
@enduml
```

## 4. SOLID / 三大原则自检

- [x] **SRP**：anchor_bar 只管锚点导航；section 只管分区视觉；connection_section 只管连接域展示；页面只管装配与 spy。
- [x] **LSP**：新 section 组件与既有 SettingsGroup 消费方式一致（children 列表），测试宿主同一（QCopyTheme + FontLoader）。
- [x] **DIP**：页面/组件只依赖 provider 接口（Riverpod），不触碰 data 层；本次 domain/data 零改动。
- [x] **ISP**：每个 section widget 只接收自己需要的回调（onRepair/onStartPairing 等），无万能参数包。
- [x] **LoD**：widget 不跨层调用；spy 状态为页面局部 ValueNotifier，不外泄全局。
- [x] **OCP**：新增分区 = 新增 section widget + 页面注册一行，不改既有组件。
- [x] **简洁优先**：5 个任务、3 个新组件文件、1 个 token 文件改动；不引入新状态管理设施。
- [x] **精准修改**：T-1 仅 core/theme + widgets 骨架；T-2 仅 settings_page；T-3 仅连接域 widgets + l10n；T-4 仅偏好/桌面/关于 widgets；T-5 仅文档与回归。

## 5. 任务拆分（tracer-bullet 垂直切片）

### T-1 设置档位 token + 组件词汇骨架
```yaml
task_id: "T-1"
task_name: "设置档位 token 与锚点条/分区组件"
module: "core/theme + features/settings/widgets"
responsibility: "提供设置页新视觉词汇：4 个档位 token、锚点条、分区头卡、键帽"
interfaces:
  - name: "SettingsAnchorBar"
    methods: ["SettingsAnchorBar({required sections, required currentIndex, required onTap})"]
  - name: "SettingsSection"
    methods: ["SettingsSection({required icon, required title, subtitle, required children})"]
  - name: "SettingsKbd"
    methods: ["SettingsKbd({required combo})"]
dependencies: []
acceptance_criteria: ["AC-2 的组件级能力（chip 渲染/选中态/状态点）", "AC-7 的 token 落位（44/28 可被消费）"]
acceptance_checklist:
  - id: "AC-T1-1"
    criterion: "锚点条按 UI §3 渲染 chip：图标+文字、选中 accentSoft 底 brand 字、连接 chip 三态色点（Given 组件测试宿主，When 渲染各状态，Then 断言样式与语义）"
    source: "设置页PRD §5 AC-2 / 设置页UI设计 §3"
    verification: "flutter test test/features/settings/settings_anchor_bar_test.dart"
    status: "pending"
  - id: "AC-T1-2"
    criterion: "QCopySettingsDimens 新增 settingsRowHeightDesktop=44 / settingsControlHeightDesktop=28 / anchorChipHeight=30 / sectionHeaderGap=24，组件消费无裸值"
    source: "设置页PRD §5 AC-7 / UI §1"
    verification: "flutter test test/core/di/sync_providers_test.dart 之外的 token 断言测试（新增 tokens 断言用例）+ rg 裸值清零检查"
    status: "pending"
principle_check: "SRP: 组件各管一层 | DIP: 只依赖 token/provider 接口 | ISP: 参数最小集"
```

### T-2 页面四分区装配 + 锚点条接线 + scroll spy
```yaml
task_id: "T-2"
task_name: "settings_page 四分区 IA 装配与锚点导航"
module: "features/settings/settings_page.dart"
responsibility: "装配 连接/偏好/（小组件）/桌面/关于 分区、锚点区两档形态、点击滚动与 spy"
interfaces:
  - name: "SettingsPage"
    methods: ["build() // Column(anchorArea, ListView(sections))"]
dependencies:
  - task_id: "T-1"
    interface: "SettingsAnchorBar / SettingsSection"
acceptance_criteria: ["AC-1", "AC-2", "AC-3", "AC-8", "AC-9", "AC-14"]
acceptance_checklist:
  - id: "AC-T2-1"
    criterion: "PRD AC-1：页面依序呈现 连接/偏好/（小组件·仅 Android）/桌面·仅桌面/关于，每分区有分区头与合并卡"
    source: "设置页PRD §5 AC-1"
    verification: "flutter test test/features/settings/settings_page_structure_test.dart（分区序与存在性断言，桌面/Android 用宿主平台桩）"
    status: "pending"
  - id: "AC-T2-2"
    criterion: "PRD AC-2：锚点条常驻（桌面标题区下/移动 AppBar 下），chip 集合=实际分区，连接 chip 带状态点"
    source: "设置页PRD §5 AC-2 / UI §2"
    verification: "settings_page_structure_test.dart（锚点区存在性 + chip 文案断言）"
    status: "pending"
  - id: "AC-T2-3"
    criterion: "PRD AC-3：点击锚点平滑滚动至分区头对齐；reduce-motion 瞬时跳转"
    source: "设置页PRD §5 AC-3 / UI §8"
    verification: "settings_page_structure_test.dart（FakeAsync 泵 ensureVisible 后断言 offset 对齐；disableAnimations 分支断言 0ms）"
    status: "pending"
  - id: "AC-T2-4"
    criterion: "PRD AC-8：480–639 档单列 + 图标 chip 无横向溢出"
    source: "设置页PRD §5 AC-8"
    verification: "settings_page_structure_test.dart（520px 宿主 size + expect 无 overflow 异常）"
    status: "pending"
  - id: "AC-T2-5"
    criterion: "PRD AC-9：移动端 AppBar 下锚点条、同一棵树（无 Platform 版式分叉）；PRD AC-14：小组件分区仅 Android、桌面分区仅桌面"
    source: "设置页PRD §5 AC-9 / AC-14"
    verification: "settings_page_structure_test.dart（窄宿主 + 平台桩断言 chip=3 / 分区存在性）"
    status: "pending"
principle_check: "SRP: 页面只管装配 | OCP: 新分区=注册一行 | LoD: spy 为页面局部"
```

### T-3 连接分区合并卡 + 信息冗余清理
```yaml
task_id: "T-3"
task_name: "连接合并卡与冗余清理"
module: "features/settings/widgets/connection_section.dart + hub/fingerprint 退役 + l10n"
responsibility: "状态带三态（含重试衔接）、地址唯一输入位、指纹/重配对行、删除重影行"
interfaces:
  - name: "ConnectionSection"
    methods: ["ConnectionSection({required onRepair, required onStartPairing})"]
dependencies:
  - task_id: "T-2"
    interface: "页面分区装配槽"
acceptance_criteria: ["AC-4", "AC-5", "AC-6", "AC-11", "AC-12"]
acceptance_checklist:
  - id: "AC-T3-1"
    criterion: "PRD AC-4：中枢地址可编辑输入位全页唯一；settingsHostHint 不再以 subtitle 展示示例地址（hub_section.dart:150 重影行删除）"
    source: "设置页PRD §5 AC-4 / P0-4"
    verification: "connection_section_test.dart（输入位计数=1）+ rg 'settingsHostHint' 断言仅输入框 hint 使用；ARB 值改用途提示"
    status: "pending"
  - id: "AC-T3-2"
    criterion: "PRD AC-5：离线态状态带转离线 tone 且出现「重试连接」，点击触发重试（语义对齐 manual-retry）"
    source: "设置页PRD §5 AC-5 / AS-7"
    verification: "connection_section_test.dart（离线 provider 桩 → 按钮可见 → tap → 重试入口被调用）"
    status: "pending"
  - id: "AC-T3-3"
    criterion: "PRD AC-6：重连中 warning tone、恢复在线回 success tone（150ms 过渡，reduce-motion 直切）"
    source: "设置页PRD §5 AC-6 / UI §8"
    verification: "connection_section_test.dart（三态 provider 桩遍历断言 tone 类）"
    status: "pending"
  - id: "AC-T3-4"
    criterion: "PRD AC-11：重新配对危险确认对话照旧；未配对「开始配对」直入配对流无对话"
    source: "设置页PRD §5 AC-11"
    verification: "connection_section_test.dart（两条交互路径断言，沿用既有 dialog 语义）"
    status: "pending"
  - id: "AC-T3-5"
    criterion: "PRD AC-12：指纹不一致警告条置顶自隐藏行为不变，连接分区内重配对入口可达"
    source: "设置页PRD §5 AC-12 / P0-9"
    verification: "既有 fingerprint_warning_bar 测试保持绿 + settings_page_structure_test 断言警告条仍置顶"
    status: "pending"
principle_check: "SRP: 连接域单一组件 | DIP: 只消费 provider | ISP: 回调最小集"
```

### T-4 偏好/桌面/关于分区 + 密度与控件统一
```yaml
task_id: "T-4"
task_name: "偏好/桌面/关于分区与密度控件统一"
module: "features/settings/widgets/{preferences_section,desktop_section,about_section}.dart"
responsibility: "偏好一卡三行、桌面一卡多行（44/28 生效）、关于、键帽/choice chip 控件统一"
interfaces:
  - name: "PreferencesSection"
    methods: ["PreferencesSection()"]
  - name: "DesktopSection"
    methods: ["DesktopSection()"]
dependencies:
  - task_id: "T-2"
    interface: "页面分区装配槽"
acceptance_criteria: ["AC-7", "AC-10", "AC-13", "AC-15", "AC-16"]
acceptance_checklist:
  - id: "AC-T4-1"
    criterion: "PRD AC-7：桌面档行高 44、控件 28、命中 32px，来自档位 token；移动档 48dp 不变"
    source: "设置页PRD §5 AC-7 / UI §1"
    verification: "preferences/desktop section widget 测试断言尺寸来自 token（宿主 desktop theme）"
    status: "pending"
  - id: "AC-T4-2"
    criterion: "PRD AC-10：主题分段三选一即时生效且保留 200ms AnimatedTheme（reduce-motion 0ms）"
    source: "设置页PRD §5 AC-10"
    verification: "既有主题过渡测试保持绿（AC-T36-4）+ preferences_section_test 断言 SegmentedButton 三段与回调"
    status: "pending"
  - id: "AC-T4-3"
    criterion: "PRD AC-13：深色模式全页对比度不低于既有审计线；状态带 tone 双模式可辨"
    source: "设置页PRD §5 AC-13"
    verification: "widget 测试在 dark 宿主渲染冒烟（无断言失败）+ 不新增色值（rg 检查仅 token 引用）"
    status: "pending"
  - id: "AC-T4-4"
    criterion: "PRD AC-15：关于分区版本/中枢版本照旧显示"
    source: "设置页PRD §5 AC-15"
    verification: "about_section 测试保持绿/适配"
    status: "pending"
  - id: "AC-T4-5"
    criterion: "PRD AC-16：快捷键键帽样式展示，录制流行为不回退"
    source: "设置页PRD §5 AC-16 / UI §5"
    verification: "desktop_section_test 断言 kbd 组件与 tap 进入录制对话（既有对话逻辑复用）"
    status: "pending"
principle_check: "SRP: 分区各自成件 | OCP: 不改既有 provider | 精准修改: 边界三文件"
```

### T-5 样式规范修订 + 全量回归
```yaml
task_id: "T-5"
task_name: "样式规范 §11.3 修订与全量回归"
module: "docs/design/desktop-ui-style-guide.md + 全量测试"
responsibility: "修订 §11.3 为壳内锚点分区单列并记录否决历史；全量 flutter test 回归清零"
interfaces: []
dependencies:
  - task_id: "T-3"
    interface: "连接分区定稿"
  - task_id: "T-4"
    interface: "其余分区定稿"
acceptance_criteria: ["AC-1 的规范文档侧确认（§11.3 与实现一致）"]
acceptance_checklist:
  - id: "AC-T5-1"
    criterion: "desktop-ui-style-guide.md §11.3 设置页小节更新为「壳内锚点分区单列」，含本版决策与历史否决（侧栏分页/折叠卡/独立窗口版）记录，与实现一致"
    source: "设置页PRD P0-8 / intake 硬约束"
    verification: "人工比读文档与 settings_page 实现；rg 检查文档不再陈述已废弃版式为现状"
    status: "pending"
  - id: "AC-T5-2"
    criterion: "全量回归：apps/qcopy_app flutter test 全绿（含既有 settings/assistant/sync 回归）"
    source: "设置页PRD §4 测试 / 仓库 TDD 纪律"
    verification: "flutter test -j 5 全量命令输出全绿"
    status: "pending"
principle_check: "SRP: 文档与回归职责单一 | 精准修改: 仅文档+测试"
```

### task_dag

```json
{
  "T-1": [],
  "T-2": ["T-1"],
  "T-3": ["T-2"],
  "T-4": ["T-2"],
  "T-5": ["T-3", "T-4"]
}
```

批次：批次 1 = T-1；批次 2 = T-2；批次 3 = T-3 ∥ T-4；批次 4 = T-5。**跨分支前置**：manual-retry 分支先合并进 master（用户已确认的工程前置），T-2 开工前完成。

## 6. 假设清单

- 假设: scroll spy 判定阈值 = 分区头顶部越过视口 25%，节流 100ms；实现抖动则降级仅点击高亮（PRD/UI 已声明可降级）
  影响: AC-T2-3 之外的 spy 体验无独立 AC，不阻塞验收
  替代方案: 仅点击高亮
- 假设: `SettingsGroup` 名称退役并入 `SettingsSection`，`settings_tiles.dart` 中旧类删除、引用全量迁移（无兼容壳）
  影响: 触及所有既有 section 引用点与测试
  替代方案: 保留 SettingsGroup 作为别名过渡
- 假设: l10n 新键 4~5 条、改值 1 条（zh/en 同步）；以 RED 测试锁文案存在性
  影响: 文案措辞在工程期微调不回门
  替代方案: 全部复用现有键（副说明省略）
- 假设: T-3 的「重试衔接」在 manual-retry 合并后实现为调用其公开入口；若该分支最终未合并，则离线态先只展示状态（PRD AS-7 替代口径）
  影响: AC-T3-2
  替代方案: 离线态仅状态展示
- 假设: 移动端锚点条使用 `SafeArea` 之内的常规 Row（非 SliverPersistentHeader），因为列表自身滚动、锚点区在 Column 固定层
  影响: 无（同一实现两端复用）
  替代方案: CustomScrollView + SliverPersistentHeader（过度设计，不取）
