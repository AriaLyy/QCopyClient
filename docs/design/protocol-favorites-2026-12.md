# QCopy 协议契约增补 · 收藏同步（2026-12）

- 角色：Rust 架构师 + Flutter 架构师（跨栈共享，两端方案的对接依据）
- 依据：`docs/design/prd-favorites-2026-12.md` §3（P0-1 / P0-3 / P0-8）、§4、§5、§8；`docs/design/intake-favorites-2026-12.md` §4（三个记录标识）
- 状态：**草案，待架构确认门**。每一条都以两端源码现状为基线核对过：中枢 `crates/gateway/src/{messages,bridge,connection}.rs`、`crates/service/src/sync.rs`、`crates/infra/src/sqlite_repos.rs`、`crates/domain/src/clipboard.rs`、`migrations/0001_init.sql`；客户端内核 `packages/qcopy_sync/lib/data/transport/lan_wire_codec.dart` 与 `data/models/messages/`
- 基线：LAN 网关契约 v1.2.1，envelope `proto = "v1"`。本文只列**变化与新增**；未列出的帧与字段一律不变
- 修订：2026-12-04 架构确认门——用户决定删除与收藏对称（离线补发 + 跨设备广播）。`BROADCAST_DELETE` 开始发射，对账快照带删除流；原「本轮不发射 `BROADCAST_DELETE`」作废

---

## 1. 传输、编码与应答关联

| 项 | 约定 |
| --- | --- |
| 编码 | JSON 文本帧 |
| 传输 | 现网为 LAN TCP 网关（默认 9443）；AUTH 成功后所有帧用会话密钥封存。本文所有帧都是 envelope 里的业务消息，**不绑定具体传输层** |
| envelope | 不变：`{ "proto": "v1", "type": "<TYPE>", "msg_id": "<hex>", "ts": <unix_ms>, "payload": {…} }` |
| `msg_id` | **中枢不回显**（`gateway/src/messages.rs:26`，每个应答新建 UUID） |
| `ts` | **中枢回显请求的 `ts`**：`bridge.rs` 的每个应答都是 `Envelope::new(kind, envelope.ts, …)` |
| 应答关联 | 请求方以「应答 `ts` == 请求 `ts`」认领应答；同一连接上**同一时刻只允许一条在途控制请求**（PIN / DELETE / FAVORITES_QUERY）。PUSH_CLIP 与控制请求之间也靠 `ts` 区分 |
| 预留字段 | 基础契约的 LAN 直连预留字段（`ext` / `type`）本增补不涉及、不改动 |

## 2. 内容键（`内容键` / content key）

- 定义：**64 位小写十六进制**，正则 `^[0-9a-f]{64}$`。
- 来源：客户端的本地键 `sha256(内容)`（内核 `Sha256Hasher`；文本取 UTF-8 字节，文件取原始字节）。同一条内容在所有设备上键相同；两台设备各复制过一次相同内容，则是两条记录共用一个键。
- 中枢把它当作**不可信标签**：只校验格式、原样保存、原样下发，不自行推导。
- 存放位置：`clipboard_records.dedup_hash`（现有列，`TEXT NOT NULL`，**没有唯一约束**，中枢现有代码从不拿它做查找）。

| 场景 | 中枢行为 |
| --- | --- |
| `PUSH_CLIP` 带 `dedup_hash` 且格式合法 | 原样存入该记录的 `dedup_hash` |
| `PUSH_CLIP` 带 `dedup_hash` 但格式非法 | 回 `ERROR{code: SCHEMA_INVALID, fatal: false}`，**不落库、不广播**（AC-19） |
| `PUSH_CLIP` 不带 `dedup_hash` | 现状不变：中枢自算 `sha256(设备|client_ts|内容)` |

## 3. 帧一览

| 帧 | 方向 | 本增补的变化 |
| --- | --- | --- |
| `PUSH_CLIP` | C → S | payload 新增可选 `dedup_hash`（新客户端必带） |
| `PIN` | C → S | `record_id` 的语义改为内容键；作用对象是「所有键相同的在世记录」 |
| `DELETE` | C → S | 同上；软删除所有键相同的在世记录并标记为用户删除，然后向其他在线设备广播 `BROADCAST_DELETE` |
| `ACK` | S → C | PIN / DELETE 的应答回显 `record_id`，可带 `reason` |
| `BROADCAST_CLIP` | S → C | 形状不变；`dedup_hash` 变为内容键，`pinned` 开始有意义 |
| `BROADCAST_PIN` | S → C | 中枢开始发射；payload 新增 `pinned` |
| `BROADCAST_DELETE` | S → C | **中枢开始发射**；形状沿用基础契约 §2.3 的 `{record_id, server_ts, by_device}` |
| `FAVORITES_QUERY` | C → S | **新增** |
| `FAVORITES_SNAPSHOT` | S → C | **新增**，仅作为 `FAVORITES_QUERY` 的应答 |
| `ERROR` | S → C | 形状不变；新增两类触发条件（见 §6） |

「在世记录」= `deleted_at IS NULL` 且未过期（已收藏的记录永不过期，`ClipboardRecord::is_expired_at`）。

## 4. 逐帧定义

记号：类型 `string` / `bool` / `int` / `array`；必填 ●，可选 ○。「旧端」指未升级的一端。

### 4.1 `PUSH_CLIP`（C → S，网关平铺方言）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `type` | string | ● | `text` / `web_url` / `image` / `file_small` / `file_large` |
| `payload` | string | ○ | 内联文本 / URL |
| `data_b64` | string | ○ | 内联 blob（图片缩略图、小文件） |
| `client_ts` | int | ● | 来源设备本地时间；幂等探测键的一半 |
| `mime` / `filename` / `size` | string / string / int | ○ | 文件元信息 |
| `storage_key` | string | ○ | 大文件的 blob 键 |
| **`dedup_hash`** | string | 新客户端 ● | **内容键**。旧客户端可省略（走 §2 第三行）。旧中枢忽略该键 |

中枢处理顺序不变（幂等探测 → 去重探测 → 配额 → 落库 → `BROADCAST_CLIP`），只多了「校验并保存 `dedup_hash`」这一步。应答不变：`ACK{server_ts, record_id, accepted, code?}`。

### 4.2 `PIN`（C → S）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `record_id` | string | ● | **内容键** |
| `pinned` | bool | ● | `true` 收藏，`false` 取消收藏 |

中枢行为：
1. `record_id` 不是合法内容键 → `ERROR{code: SCHEMA_INVALID, fatal: false}`。
2. `UPDATE clipboard_records SET pinned = ? WHERE dedup_hash = ? AND deleted_at IS NULL`；影响行数为 0 → `ACK{accepted: false, code: "NOT_FOUND", record_id, reason}`。
3. 否则 `ACK{accepted: true, record_id}`，并向**除发起设备之外的所有在线设备**发 `BROADCAST_PIN`。

语义：幂等；**后到达中枢者胜**（按到达顺序，不做时间戳比较）。`server_ts` 与 `expires_at` 不变（收藏不是内容时间上的新事件，回放游标不受影响）。

### 4.3 `DELETE`（C → S）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `record_id` | string | ● | **内容键** |

中枢行为：
1. 格式非法 → `ERROR{code: SCHEMA_INVALID, fatal: false}`。
2. 取出所有 `dedup_hash = ? AND deleted_at IS NULL` 的记录；一条也没有 → `ACK{accepted: false, code: "NOT_FOUND", record_id, reason}`。重复发送同一删除因此得到 `NOT_FOUND`，客户端视为已成立。
3. 逐条软删除（写 `deleted_at`、`pinned = 0`、`user_deleted = 1`），并**按记录逐条**释放其 `blob_storage_key` 的引用计数（E18）。
4. `ACK{accepted: true, record_id}`，并向**除发起设备之外的所有在线设备**发 `BROADCAST_DELETE`。

`user_deleted` 是新增列（中枢迁移 `0012`）：把用户删除与 TTL 过期清理区分开——两者写的是同一个 `deleted_at`，只有用户删除进入对账的删除流（§4.8）。仪表板 REST 删除不置这个标记，也不广播（现状不变）。

仪表板 REST `DELETE /api/history/:id`（按中枢 UUID）不变。

### 4.4 `ACK`（S → C）

| 字段 | 类型 | PUSH_CLIP 应答 | PIN / DELETE 应答 | 说明 |
| --- | --- | --- | --- | --- |
| `accepted` | bool | ● | ● | |
| `server_ts` | int | ● | 不带 | 仅推送应答是时钟权威；内核给缺失值补 0，消费者不得据此推进游标 |
| `record_id` | string | ● | **●（新增，回显）** | 推送：中枢记录 UUID；PIN / DELETE：请求里的内容键 |
| `code` | string | ○ | ○ | `NOT_FOUND` / `QUOTA_EXCEEDED` |
| `reason` | string | ○ | ○ | 人类可读说明，仅用于日志 |
| `storage_key` | string | ○ | 不带 | 推送持久化成功时 |

旧中枢的 PIN / DELETE 应答只有 `{accepted}`，既不回显 `record_id`、也无法与推送应答区分——新客户端把这种应答视为**未确认**（见 §5 客户端规则）。

### 4.5 `BROADCAST_CLIP`（S → C，形状不变）

payload 即中枢 `ClipboardRecord` 的 JSON：`id`、`server_ts`、`source_device`、`client_ts`、`type`、`payload`、`blob_storage_key`、`filename`、`mime`、`size`、`dedup_hash`、`pinned`、`expires_at`。

| 字段 | 本增补后的含义 |
| --- | --- |
| `dedup_hash` | 推送带了内容键时即内容键；否则是中枢自算的旧键 |
| `pinned` | `true` 表示中枢上已收藏。新客户端落地时必须保留该值 |

新设备全量同步走同一条路径（回放查询本就排除已软删记录、带 `pinned`），因此删除过的内容不出现、收藏过的内容带星落地（AC-17、E16）。

### 4.6 `BROADCAST_PIN`（S → C，中枢开始发射）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `record_id` | string | ● | 内容键 |
| `pinned` | bool | ● | **新增** |
| `server_ts` | int | ● | 中枢发出时间（unix_ms），仅作信息 |
| `by_device` | string | ● | 发起收藏变更的设备 id |

收件人：除发起设备外的所有在线设备。不持久化、不回放、不推进任何游标。旧客户端能解析该帧（未知字段被忽略），现行版本明确不处理它。

### 4.6b `BROADCAST_DELETE`（S → C，中枢开始发射）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `record_id` | string | ● | 内容键 |
| `server_ts` | int | ● | 中枢发出时间（unix_ms），仅作信息 |
| `by_device` | string | ● | 发起删除的设备 id |

形状与基础契约 §2.3 一致——客户端内核的 `BroadcastChangePayload` 早已按 `{record_id, server_ts, by_device}` 解析这一帧。收件人：除发起设备外的所有在线设备。不回放、不推进任何游标；它对应的持久事实是记录上的 `deleted_at` 与 `user_deleted`，离线设备靠对账快照补齐（§4.8）。

### 4.7 `FAVORITES_QUERY`（C → S，新增）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `keys` | array&lt;string&gt; | ● | 本设备**本地已收藏**的内容键，可为空数组。逐项校验类型，不校验格式 |
| `deleted_since` | int | ○ | 本设备的**删除游标**：上次快照给的 `deleted_cursor`；首次为 0。缺省按 0 处理 |

### 4.8 `FAVORITES_SNAPSHOT`（S → C，新增）

| 字段 | 类型 | 必填 | 说明 |
| --- | --- | --- | --- |
| `pinned` | array&lt;string&gt; | ● | 中枢上**全部**「在世且 `pinned = 1`」记录的内容键，去重，顺序不作约定 |
| `missing` | array&lt;string&gt; | ● | 请求 `keys` 中、在中枢**没有任何在世记录**的那些（子集） |
| `deleted` | array&lt;object&gt; | ● | 中枢上 `user_deleted = 1` 且 `deleted_at >= deleted_since` 的记录，每项 `{record_id: 内容键, deleted_at: unix_ms}`；同一键有多条记录时取最大的 `deleted_at`，按键去重。过期清理（TTL）与仪表板删除的记录不在其中 |
| `deleted_cursor` | int | ● | 本快照覆盖到的最大 `deleted_at`；`deleted` 为空时等于请求里的 `deleted_since` |

规模：与「中枢收藏数 + 请求键数 + 上次对账以来的用户删除数」成正比，与历史总量无关。请求里某个键既不在 `pinned` 也不在 `missing`，表示「中枢有这条记录，但未收藏」。

删除流用 `>=` 而不是 `>`：同一毫秒内的第二次删除不会因为游标恰好落在边界上而漏掉，代价是边界那一条可能重复出现——客户端的删除是幂等的。

只在 `BROADCAST_PIN` 之外补齐离线期间的变更，二者合起来满足 P0-3：在线实时、离线对账；不做定时轮询。

## 5. 客户端规则（规范性，供两端测试对照）

1. **发送 `dedup_hash`**：内核 `LanWireCodec` 出站 `PUSH_CLIP` 保留 `dedup_hash`（现状是故意丢弃）。
2. **入站保留 `pinned`**：`BROADCAST_CLIP` 落地时 `pinned` 写入本地行。
3. **控制请求串行**：同一时刻一条在途；应答按 `ts` 认领；`record_id` 回显存在时还须相等，否则丢弃该应答继续等。超时未认领 → 视为未确认，**不重试到死**，留待下次重连。
4. **`PIN` 的 `NOT_FOUND`**：条目本地为已收藏 → 标为「仅本机收藏」；本地为未收藏 → 标为无需同步。
5. **`PIN` 收到 `ERROR`**（任何 code）：与 `NOT_FOUND` 同样处理并记日志。
6. **`FAVORITES_QUERY` 收到 `ERROR`**（含旧中枢的 `SCHEMA_INVALID: unknown type`）或超时：跳过本次对账并记日志，本地状态不变（AC-18、E15）。
7. **重连顺序**：AUTH 成功 → 先补发离线期间的内容（现有离线队列）→ 再补发待发的删除与收藏 → 最后对账（AC-10、E9、E22）。
8. **对账应用规则**（`k` 为本地行的键）：
   - 本地行 `pin_sync ≠ pending` 且 `k ∈ pinned` → `pinned = true`，`pin_sync = synced`（AC-8、AC-9）。
   - 本地已收藏、`pin_sync ≠ pending`、`k ∉ pinned` 且 `k ∈ missing` → 保留收藏，`pin_sync = localOnly`（E7、E17）。
   - 本地已收藏、`pin_sync ≠ pending`、`k ∉ pinned` 且 `k ∉ missing` → 取消本地收藏（别处取消了，AC-8）。
   - 本地行 `pin_sync = pending` → 不动，等补发结果（AC-10、E4、E8）。
   - 快照里有、本地没有的键 → 忽略；该内容之后落地时自带 `pinned = true`（E16）。
9. **`BROADCAST_PIN`**：`by_device` 是自己 → 忽略；本地有该键且 `pin_sync ≠ pending` → 应用 `pinned` 并标 `synced`；本地没有 → 忽略。
10. **删除本地生效**：本地行硬删与待发删除（`pending_deletes` 表）在**同一事务**里写入；撤销窗口内撤销时，同一事务还原两者（E23、E24）。
11. **补发删除**：`DELETE{record_id: 键}`，与 PIN 共用同一条串行通道与应答认领。`accepted: true` 或 `NOT_FOUND` → 移出待发队列；超时、离线或 `ERROR` → 保留，留待下次重连。
12. **`BROADCAST_DELETE`**：`by_device` 是自己 → 忽略；本地有该键 → 走本地删除路径（硬删、发 `ledger.removed`、清掉它在待发删除与待发收藏里的痕迹）；本地没有 → 忽略。不提供撤销。
13. **本机重新复制同键内容**：该内容落地时如果键还在待发删除里 → 撤回那条待发删除（E22）。
14. **对账里的 `deleted`**：逐条按第 12 条处理，最后保存 `deleted_cursor`（AC-25）。

## 6. 错误码（本增补涉及的部分）

| code | 触发 | 致命性 | 客户端处理 |
| --- | --- | --- | --- |
| `SCHEMA_INVALID` | `PUSH_CLIP.dedup_hash` 或 `PIN` / `DELETE.record_id` 格式非法；未知帧类型（现状） | `fatal: false` | 推送：按现有路径抛 `PushClipException`、不重排队。控制请求：见 §5 第 5、6 条 |
| `NOT_FOUND` | `PIN` / `DELETE` 没有匹配任何在世记录 | 以 `ACK{accepted:false}` 表达 | 见 §5 第 4 条；收藏保留为「仅本机收藏」（E7）；删除移出待发队列，本地删除照常成立 |
| `INTERNAL` | 存储失败 | `fatal: false` | 与现状一致 |
| `QUOTA_EXCEEDED` | 推送超配额 | `ACK{accepted:false}` | 与现状一致 |
| `CURSOR_OUT_OF_TTL` | 回放游标早于保留窗口 | `fatal: false` | 与现状一致 |

## 7. 版本策略与兼容规则

- envelope `proto` 仍为 `"v1"`，本次全部是**增量变化**，不升版本号。
- 规则 1：**中枢不得主动推送旧客户端不认识的帧类型**——客户端把未知帧类型当作连接级错误。因此新增帧只能是「客户端请求 → 中枢应答」（`FAVORITES_QUERY` → `FAVORITES_SNAPSHOT`）；`BROADCAST_PIN` 是既有帧类型。
- 规则 2：新增字段一律可选；两端的 JSON 解析都忽略未知键（中枢按键名取值，客户端 `json_serializable` 默认不拒绝未知键）。
- 规则 3：语义变更不做兼容（需求探索 D9「不考虑旧版本的收藏」）：`record_id` 从此是内容键；修复前中枢按旧算法存键的记录不受影响、也不回填（E13）。
- 规则 4：应答关联不依赖 `msg_id`（见 §1）。

过渡期行为（不作为目标，只保证不崩）：

| 组合 | 行为 |
| --- | --- |
| 新客户端 + 旧中枢 | `dedup_hash` 被忽略；`FAVORITES_QUERY` 得到 `ERROR SCHEMA_INVALID` → 跳过对账；`PIN` 的应答不带 `record_id` → 视为未确认，待发状态保留，下次重连重发。现状的收藏在中枢上本来就不生效，无回退 |
| 旧客户端 + 新中枢 | 不带 `dedup_hash` 的推送走旧算法；旧客户端的 `PIN` 若恰好发的是内容哈希则可能命中新客户端推送的记录，否则得到 `NOT_FOUND`；能解析 `BROADCAST_PIN` / `BROADCAST_DELETE`（都是既有帧类型与形状），不处理 |

## 8. 鉴权流程

不变：`AUTH` → `AUTH_CHALLENGE` → `AUTH_PROOF` → `AUTH_OK`（LAN 网关在 `connect()` 内完成）。本增补的每条消息都只走已认证通道。

## 9. 待确认（随架构确认门）

| # | 假设 | 替代方案 |
| --- | --- | --- |
| ARCH-AS-1 | 内容键复用 `dedup_hash` 列，不新增列 | 新增 `content_key` 列（多一次迁移、两套键并存） |
| ARCH-AS-2 | 对账采用「上报本地收藏键 + 回 `pinned` 全集与 `missing` 子集」 | 只回 `pinned` 清单（分不清「被取消」与「记录已无」，E17 无法满足）；快照带墓碑（大小随历史总量增长） |
| ARCH-AS-3 | 应答关联用「请求 `ts` 回显」，不新增区分字段 | `ACK` 加 `for` 字段标明应答的请求类型（中枢要改，旧中枢仍无法区分） |
| ARCH-AS-4 | 不做能力协商，新客户端对旧中枢靠错误应答容错 | `AUTH_OK` 增加 `features` 数组（两端都要改握手） |
| ARCH-AS-5 | ~~`BROADCAST_DELETE` 本轮不发射~~ **已由用户决定（2026-12-04）：发射，客户端处理** | — |
| ARCH-AS-6 | `PIN` / `DELETE` 的键格式非法时回 `ERROR SCHEMA_INVALID`；`FAVORITES_QUERY.keys` 只校验类型 | 三处统一严格校验（本地若有旧键形的行会让整次对账失败） |
| ARCH-AS-14 | 离线设备重连后补齐删除：对账快照带「上次对账以来用户删除的键」，中枢用新列 `user_deleted` 把用户删除与过期清理区分开 | 不补齐（离线设备保留已被他机删除的内容）；或由中枢按设备水位主动补推删除（要在中枢为每台设备维护一条删除水位）；或过期清理也进删除流（过期内容在各设备上同步消失） |
| ARCH-AS-15 | 仪表板 REST 删除不置 `user_deleted`、不广播（现状：仪表板删除从不传播到设备） | REST 删除也广播并进入删除流 |
| ARCH-AS-16 | 冲突规则对删除同样适用：A 离线删除了 X（待发）期间 B 复制了同一内容，A 重连后 X 在中枢、A、B 三处都被删除（删除后到达中枢） | 保护更新的副本（要比较时间戳，与 AS-3 相悖） |
