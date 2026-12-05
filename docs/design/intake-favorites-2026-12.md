# QCopy 收藏 · 需求探索共识（2026-12）

- 依据：与用户的需求探索问答（2026-12-03，两轮）+ 客户端与中枢源码走查 + 一次性探针测试
- 范围：QCopyClient（`apps/qcopy_app` + `packages/qcopy_sync`）与中枢（`D:\WeokSpace\QCopy\hub`）
- 角色：flutter-tdd-orchestrator
- 状态：**用户尚未给出「✅ 共识达成」信号**，并在被问及时以「继续」答复。§2 是用户明确选择的；§3 是编排器按最佳判断采用的默认口径，随 PRD 确认门一并复核；§6 是仍待用户拍板的问题。

---

## 1. 原始需求与背景

用户原话：「完善客户端的收藏功能」。

代码里「收藏」与「置顶」是同一个标志 `RecentItem.pinned`，入口有三处：文件页侧栏「已收藏」、⌘K 汇总面板「收藏」tab、行右键菜单「置顶 / 取消置顶」。桌面端自 `d99ab3e` 起支持未配对可用（本地优先），收藏是少数仍要求在线可写的操作之一。

## 2. 已确认的决定（用户明确选择）

| # | 事项 | 结论 | 来源 |
| --- | --- | --- | --- |
| D1 | 模块名 | **收藏**（新建模块）。文档目录、分支命名、issue 标题都用它 | 第一轮 |
| D2 | 技术栈 | **Flutter 客户端为主 + Rust 中枢跨栈任务**（`cross_stack: true`） | 第一轮 |
| D3 | 文档落点 | 写入仓库 `docs/design/`（SiYuan 与 Gitea 系列 skill 在当前会话不可用） | 第一轮 |
| D4 | 客户端范围 | 四项全做：离线可收藏、多界面状态一致、文案图标统一为「收藏」、手机端收藏筛选 | 第一轮 |
| D5 | 重连补齐 | **实时广播 + 重连对账**：中枢实现 `BROADCAST_PIN`；每次重连后客户端向中枢取一次收藏清单对账 | 第一轮 |
| D6 | 排序 | **按内容时间，不改**。不引入收藏时间字段，不动数据库与协议 | 第一轮 |
| D7 | 收藏不被挤出列表 | **纳入本次**。加载规则改为「全部收藏 + 最近未收藏内容」 | 第二轮（PRD 评审） |
| D8 | 对账时机 | **仅重连成功后与启动时已在线**，不做定时轮询 | 第二轮（PRD 评审） |
| D9 | 旧版本 | **不考虑旧版本的收藏。** 不以旧客户端、存量数据作为决策依据，不写兼容代码 | 第二轮（PRD 评审） |
| D10 | 删除 | **一并修**：与收藏共用同一处解析，语义为按内容键软删除 | 第二轮（PRD 评审） |
| D11 | 「已收藏」的位置 | **提升为导航栏顶层项，与「文件」平级**；不再作为「文件」的子项。点开是收藏页，列出所有已收藏内容 | 用户指令（2026-12-03，架构阶段中追加） |

## 3. 采用中的默认口径（随 PRD 确认门复核）

| # | 口径 | 状态 |
| --- | --- | --- |
| A1 | **冲突规则**：两台设备对同一条收藏状态相反时，以最后到达中枢的状态为准；各设备重连对账后与中枢一致 | 待确认（PRD AS-3） |
| A2 | **中枢没有的记录**：PIN 找不到记录时中枢回 `NOT_FOUND`；客户端把该收藏保留为「仅本机收藏」，对账时不清除 | 待确认（PRD AS-4） |
| A3 | **手机端入口**：聊天页筛选菜单加「收藏」。更正（2026-12-03）：手机没有文件页（`Routes.files` 属 desktop-only surfaces），所以这是手机端唯一的收藏入口，不再是假设 | 事实更正，无需确认 |
| A4 | **文案**：中英文同步；快捷键 Ctrl+P 不变 | 文案部分已由 D4 确认；快捷键待确认（PRD AS-8） |
| A5 | **非功能**：点击即本地生效；全链路 pipeline 日志；三端门控测试 | 已写入 PRD §4 |
| A6 | **协议契约**：新增与变更的帧按代码现状整理成契约文档落 `docs/design/` | 已由 D3 确认（PRD AS-13） |
| A7 | **中枢仓库**：同样走 release 分支 + worktree + PR；**不打 tag、不装机** | 待确认（PRD AS-12） |
| A8 | **记录标识在中枢侧修**：客户端转发自己的 `dedup_hash`，中枢保存并按它解析 PIN / DELETE | 用户给出约束 D9 后由编排器选定；架构确认门复核（PRD AS-1） |
| A9 | ~~存量记录按（来源设备，`client_ts`）兜底匹配~~ | **已撤销**（D9：不考虑旧版本） |
| A10 | **收藏不被挤出列表** | **已确认**（D7） |
| A11 | ~~删除不纳入本次~~ | **已反转**（D10：一并修） |

## 4. 现状与缺口（证据）

证据级别：**已复现** = 有运行时测试输出；**代码走查** = 读两端源码得出，尚无运行时测试。

| # | 缺口 | 证据 | 级别 |
| --- | --- | --- | --- |
| G1 | **收藏与删除从未写进中枢。** 客户端 PIN / DELETE 帧的 `record_id` 取自本地键，中枢却按自己的 UUID `id` 查找，永远匹配不到；且不检查影响行数，照回 `accepted: true` | 探针 `tmp/favorites-probe/hub-pin-identity-probe.log`：`accepted=true`、`pinned_after=false` | 已复现 |
| G2 | **不跨设备。** 中枢 `LanBroadcaster` 只实现 `broadcast_clip`，`broadcast_pin` 是默认空实现；PIN 不改 `server_ts`，增量回放不会补发；客户端明确不处理 `BROADCAST_PIN` | hub `gateway/src/bridge.rs:128-141`、`service/src/sync.rs:140-149`、`infra/src/sqlite_repos.rs:139-140`；client `services/sync_session.dart:587-595` | 代码走查 |
| G3 | **离线 / 未配对时点收藏无反应。** 先发中枢，失败即返回，三个界面的 notifier 原样不动，也没有任何提示 | client `domain/usecases/pin_item.dart:92-98`；`file_list_providers.dart:635-655`、`assistant_providers.dart:414-428`、`history_popup_providers.dart:235-255` | 代码走查 |
| G4 | **三个界面各持一份 items。** 收藏只更新当前界面与本地库；其他界面只在新剪贴内容落地时重读（`clipLedgerProvider` 流在收藏变更时不发事件） | client `services/clip_ledger.dart:52-69`；三个 notifier 的 `build()` 只订阅该流 | 代码走查，待失败测试坐实 |
| G5 | **文案图标混用。** 侧栏与面板叫「收藏」配星标；菜单叫「置顶 / 取消置顶」配图钉；分组头「已置顶」 | `l10n/app_zh.arb`：`itemPinAction`、`itemUnpinAction`、`fileListButtonPin`、`fileListButtonUnpin`、`fileListPinnedSection`、`sectionPinned`、`emptyPinnedTitle`、`emptyPinnedBody`、`a11yItemPinnedState`、`historyPinTooltip`、`historyUnpinTooltip` | 代码走查 |
| G6 | **手机端没有「只看收藏」。** `AssistantFilter` 只有全部 / 文本 / 图片 / 文件，收藏只以置顶分区的形式出现在列表顶部 | client `features/assistant/assistant_state.dart:19-31` | 代码走查 |
| G7 | **收藏会被新内容挤出列表。** `getRecent(200)` 是 `ORDER BY server_ts DESC LIMIT 200`，不给收藏留位置；一条收藏被之后 200 条内容挤过去后，从所有界面消失（数据仍在本地库） | kernel `data/datasources/local_store.dart:314-322`；三个界面的加载上限均为 200 | 代码走查 |

### G1 的三个记录标识

| 标识 | 怎么来的 | 谁在用 |
| --- | --- | --- |
| A | 中枢生成的 UUID `id`（hub `domain/src/clipboard.rs` `ClipboardRecord::new`） | 中枢 PIN / DELETE 按它找记录（`infra/src/sqlite_repos.rs:214-222`）；只出现在 ACK 与 `BROADCAST_CLIP` 的 `record_id` 里 |
| B | 中枢自算 `dedup_hash = sha256(设备\|client_ts\|内容)`（hub `service/src/sync.rs:268`） | **接收方**客户端的本地键（线上字段 `dedup_hash`） |
| C | 客户端内容哈希 `sha256(内容)`（kernel `data/sync/sha256_hasher.dart`） | **来源设备**自己的本地键。客户端上报了，但线上编解码故意丢弃（`lan_wire_codec.dart:103-108`），中枢不读 |

客户端 PIN 发的是 B 或 C，中枢找的是 A。中枢自己的测试都是用 ACK 返回的 `record_id` 去钉，所以中枢侧测试全绿。

### 已排除的疑点

- 「老条目收藏不生效」不成立：本地镜像查找上限（`kMirrorLookupLimit = 200`）与各列表加载上限一致，超出上限的条目本来就不可见。但 D7 落地后收藏优先加载，这个上限需要一并处理（已写入 PRD 边界情况）。

## 5. 范围

**包含**

- 客户端：离线 / 未配对可收藏并持久化，联网后自动补发；多界面状态一致；文案图标统一；手机端筛选入口；收藏不被挤出列表；处理 `BROADCAST_PIN`；重连对账；推送帧转发自己的内容键。
- 客户端壳层：「已收藏」提升为导航栏顶层项并新增收藏页（D11）。
- 中枢：保存客户端上报的内容键；PIN / DELETE 按内容键解析，找不到回 `NOT_FOUND`；实现收藏变更广播；提供收藏清单查询。
- 两端：新增与变更帧的契约文档。

**不做**

- 删除的跨设备同步与离线补发。
- 收藏时间排序、收藏分组 / 标签 / 备注、⌘K「新建片段」tab。
- 旧客户端与存量数据的兼容、数据迁移与回填（D9）。
- 中枢发版、打 tag、NAS 装机。

## 6. 待用户拍板

| # | 问题 | 当前状态 |
| --- | --- | --- |
| Q1 | 记录标识在哪端修 | 用户给出约束（D9）后编排器选中枢侧（A8）；架构确认门复核 |
| Q2 | 删除是否纳入 | 已定：纳入（D10） |
| Q3 | 其余默认口径 | 随 PRD 确认门一并复核 |
| Q4 | 两端 release 分支的迭代版本号 | 架构确认时确定 |

## 7. 流程适配说明

- SiYuan MCP 不可用：全部文档落 `docs/design/`，文件名沿用现有 `prd-e-*` / `arch-e-*` 的惯例。
- Gitea 系列 skill 不可用：到 issue / PR 阶段用当时可用的工具执行并如实报告，不编造结果。
- 子代理未获明确授权：PM、UI、架构、工程各角色由主会话按角色契约依次扮演，每次只读该角色声明的输入。
- 写入后的读回验证：以文件写入工具的成功回执为准。
- 探针测试是 `crates/gateway/tests/bridge_test.rs` 的一次性副本，跑完即删，中枢工作区保持干净；探针源码保存在 `tmp/favorites-probe/probe_snippet.rs`。
