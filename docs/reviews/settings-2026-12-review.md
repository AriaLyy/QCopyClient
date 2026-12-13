# 设置页重设计 · Review 报告汇总（2026-12-12）

> 依据：flutter-tdd-orchestration CODE_REVIEW 4 维评分（A 单元测试 / B 对照 PRD / C 对照技术方案 / D 打回次数，满分 40，≥36 合并）。
> 评审人：编排器（本地履行）；全部 PR 经 Gitea ai-review 门禁（pull_request 状态检查）后合并。

| 批次 | Issue | PR | Commit | A | B | C | D | 总分 | AC | 结论 |
|---|---|---|---|---|---|---|---|---|---|---|
| T-1 token+组件骨架 | #160 | #165 | 88030e6 | 10 | 10 | 10 | 10 | **40** | 2/2 | 合并+验收关 |
| T-2 页面装配+锚点 | #161 | #166 | c5a06b9 | 9 | 10 | 10 | 10 | **39** | 5/5 | 合并+验收关 |
| T-3 连接合并卡 | #162 | #167 | 2fafa3f | 9 | 10 | 10 | 10 | **39** | 5/5 | 合并+验收关 |
| T-4 三分区拍平+密度 | #163 | #168 | 1cca7ff | 9 | 10 | 10 | 10 | **39** | 5/5 | 合并+验收关 |
| T-5 规范修订+回归 | #164 | #169 | 6e23527 | 10 | 10 | 10 | 10 | **40** | 2/2 | 合并+验收关 |

评分说明：T-2/T-3/T-4 的 A 维扣 1 分——新增交互（锚点滚动/spy 手感、28 盒内分段控件视觉、
状态带双按钮并排）由 widget 测试覆盖行为与 token 契约，真机手感验证列为遗留（见各 PR
遗留清单），不影响 AC 判定。

## 验收汇总

| 指标 | 值 |
|---|---|
| PR 合并 | #165 / #166 / #167 / #168 / #169（全部 ai-review 通过） |
| merge commits | 见各 issue 验收正文 |
| Issue 验收 | #160(2/2) #161(5/5) #162(5/5) #163(5/5) #164(2/2) —— 全部 [x] 后关闭 |
| 全量回归（最终 tip） | apps/qcopy_app `flutter test --concurrency=5`：**1617 通过 / 0 失败 / 2 skipped** |
| 新增门控测试 | 锚点条 10 + token 2 + 页面结构 8 + 连接分区 7 + 偏好桌面 5 = **32 条**（全部先 RED 后 GREEN） |
| 既有测试适配 | 等价断言迁移（纵向 Scrollable/分区标题谓词/平台宿主显式声明/组头退役标记），无删弱 |

## 交付物索引

- 需求共识：`docs/design/intake-settings-2026-12.md`
- PRD（确认门已过）：`docs/design/prd-settings-2026-12.md`
- UI 设计（确认门已过）：`docs/design/ui-settings-2026-12.md`
- 技术方案（确认门已过）：`docs/design/arch-settings-2026-12.md`
- A2A 载荷：`docs/design/a2a-settings-flutter-2026-12.json`
- 三版预览稿（方案 B 选定）：`docs/design/previews/qcopy-settings-{index,A,B,C}.html`
- 样式规范修订：`docs/design/desktop-ui-style-guide.md` §11.3（PR #169）

## 遗留（跨任务汇总，均不阻塞验收）

1. scroll spy 手感（100ms 节流 / 25% 阈值）待真机确认；抖动则按 PRD AS-4 降级为仅点击高亮
2. 28 控件盒内分段控件的视觉压缩度待真机确认
3. ~~状态带右侧探测按钮与重试按钮并排（canRetry 时）的宽度表现待真机确认~~ —— 已处置，见下节（issue #175）
4. ~~同步限制块的原生 Padding 行视觉与行式兄弟的统一（后续迭代）~~ —— 已处置，见下节（issue #175）
5. ~~组件内具名常量（kAnchorStatusDotSize=7 / kSectionGlyphBlock=30）后续可提升为正式 token~~ —— 已处置，见下节（issue #175）
6. **新增**：全 app 的 `TextButton` 文字没走 Inter（`textButtonTheme` 的 `textStyle` 覆盖丢了字体族，实际渲染成平台默认字体）—— issue #176，待修

## 遗留处置（2026-12-13，issue #175 · T-F）

遗留 #3 / #4 / #5 按 TDD 清理，全部先 RED 后 GREEN（PR 见 issue #175）。

| 遗留 | 处置 | 新增门控 |
|---|---|---|
| #5 组件常量 | `kAnchorStatusDotSize` / `kSectionGlyphBlock` 提升为 `QCopySettingsDimens.anchorStatusDotSize` / `.sectionGlyphBlock`，组件消费 token，旧常量删除 | `settings_tokens_test` +2 |
| #4 同步限制块 | 三个裸 `Padding` 块 + 原生 `SwitchListTile` → 两个 `SettingsTile` 行（标题 + 规则文案 subtitle + 胶囊/自定义输入的 `Wrap` 控件块；横幅开关行与兄弟行同规格） | `sync_limit_section_test` +6 |
| #3 状态带 | 首行与动作行改 `OverflowBar`：放得下同排左右贴边，放不下整体换行；两颗按钮仅在无法同排时上下叠放 | `connection_section_test` +5 |

**登记假设的实测修正**（真实字体矩阵：设计字体 Inter / Windows 实际渲染 Segoe UI × 5 档宽度 × 4 档字号 × 中英文 × 有无探测反馈，共 240 组；修复前后各跑一遍）：

- 登记时写的「iconRail 520 溢出」**不成立**：英文两颗按钮合计 268px / 可用 382px，到 1.5 倍字号都不溢出。520 档的真问题是探测反馈被挤到只剩 57px（约 4 个字符）。
- 真正的溢出在**手机窄屏 + 放大字号（英文）**：360 宽 ≥1.15 倍、320 宽默认字号。
- 修复后 240 组全部无溢出；520 档探测反馈完整显示（成功 148px / 失败原因 314px）。
- 顺带发现并同批修复：状态带**首行**在手机窄屏大字号下被不可压缩的等宽地址挤成逐字断行（「Not co / nnected / d」），中文不受影响。该项超出 AC-F3 的原文字（动作行），已在 issue 中显式扩入。
- 另一个副产物：状态带按钮的字体度量与设计不符 → 全 app `TextButton` 文字未走 Inter，登记为 issue #176，**不在本批修**。

**基线对照**：最终版 13 条新增用例对未修复代码 **11 红**（token 2 / 限制块 5 / 状态带 4）；2 条宽带观感护栏在基线上即绿，证明宽带布局未被改动。
