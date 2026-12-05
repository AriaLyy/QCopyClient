# 收藏 · 中枢技术方案（2026-12）

- 角色：Rust 架构师
- 输入：`docs/design/prd-favorites-2026-12.md`（收藏 PRD）；模块名「收藏」；协议契约 `docs/design/protocol-favorites-2026-12.md`（跨栈共享）
- 工程：`D:\WeokSpace\QCopy\hub`（独立 git 仓库，远端 `origin` = gitea `QCopy.git`）
- 状态：**草案，待架构确认门**。所有「现状」均读自源码并标注位置；`task` 的验收标准初始状态一律 `pending`
- 修订：2026-12-04 架构确认门——用户决定删除与收藏对称（离线补发 + 跨设备广播）。中枢开始发射 `BROADCAST_DELETE`，对账快照带删除流，新增迁移 `0012`（列 `user_deleted`）

---

## 1. 目标与范围

让收藏与删除真正在中枢生效，并同步到其他设备（PRD P0-1、P0-3、P0-8 的中枢部分）：

1. 保存客户端上报的内容键；`PIN` / `DELETE` 按内容键解析，找不到回 `NOT_FOUND`，不再假装成功。
2. 收藏与删除的变更实时广播给其他在线设备。
3. 提供对账快照（收藏清单 + 上次对账以来的用户删除），供客户端重连后补齐。

**不做**：发版 / 打 tag / NAS 装机、仪表板的新接口与仪表板删除的传播、数据回填。

## 2. 现状与缺口（证据）

| # | 事实 | 位置 |
| --- | --- | --- |
| H1 | 业务帧分发只认 `PING` / `PUSH_CLIP` / `SYNC` / `PIN` / `DELETE`，其余回 `ERROR{code: SCHEMA_INVALID, fatal: false}`——**不断连** | `crates/gateway/src/bridge.rs:335-352` |
| H2 | `PUSH_CLIP` 只读 `type / payload / data_b64 / client_ts / mime / filename / size / storage_key`，**不读 `dedup_hash`** | `bridge.rs:354-391` |
| H3 | `dedup_hash` 由中枢自算 `sha256(设备\|client_ts\|内容)`，只被保存与下发，**从不用于查找**；幂等探测走 `(source_device, client_ts)`。它调用的方法名叫 `find_by_dedup(device_id, client_ts)`——名字里的 dedup 指幂等探测，**不是**按 `dedup_hash` 列查，别被误导 | `crates/service/src/sync.rs:212-218, 268`；`crates/domain/src/traits.rs:62-67`；`migrations/0001_init.sql:25` |
| H4 | `clipboard_records.dedup_hash TEXT NOT NULL`，**无唯一约束**；`pinned INTEGER NOT NULL DEFAULT 0`；`deleted_at INTEGER`（软删除） | `0001_init.sql:6-19` |
| H5 | `pin` / `soft_delete` 按 UUID `id` 更新，**不检查影响行数**，查不到也返回 `Ok`，桥接层据此回 `accepted: true` | `crates/infra/src/sqlite_repos.rs:214-235`；`bridge.rs:465-510` |
| H5a | `SyncService::handle_pin` / `handle_delete`（按 UUID）在生产代码里只有桥接层一个调用方；仪表板删除直接调仓储的 `soft_delete(id)`，不经过它们。既有测试 `bridge_test.rs::pin_and_delete_ack`、`sync_test.rs::handle_pin_toggles_flag` / `handle_delete_removes_record` / 「AC-T8-2 删除释放引用计数」断言的都是这条按 UUID 的旧路径 | `crates/gateway/src/bridge.rs:481, 502`；`crates/api/src/routes/history.rs:100`；`crates/service/tests/sync_test.rs:286-367` |
| H6 | `PIN{record_id, pinned}` 本来就带 `pinned`（收藏与取消共用一帧）；`DELETE{record_id}` | `bridge.rs:470-480, 496-501` |
| H7 | `Broadcaster::broadcast_pin` / `broadcast_delete` 是默认空实现，`LanBroadcaster` 只实现了 `broadcast_clip`——**PIN / DELETE 之后没有广播** | `sync.rs:137-150`；`bridge.rs:127-142` |
| H8 | 应答不回显 `msg_id`，但回显请求的 `ts`；PIN / DELETE 的应答只有 `{accepted}` | `crates/gateway/src/messages.rs:26-34`；`bridge.rs:482, 503` |
| H9 | 回放查询 `WHERE server_ts > ? AND deleted_at IS NULL`，返回整条 `ClipboardRecord`（含 `pinned`、`dedup_hash`）——`BROADCAST_CLIP` 的 payload 就是它 | `sqlite_repos.rs:135-147`；`bridge.rs:298-311`；`crates/gateway/src/connection.rs:121-126` |
| H10 | TTL 清理只软删「未收藏且已过期」的记录；收藏的记录永不过期 | `crates/service/src/ttl.rs:108`；`crates/domain/src/clipboard.rs:164-166` |
| H11 | 仪表板删除走 REST，按 UUID，自带存在性检查；仪表板没有收藏入口 | `crates/api/src/routes/history.rs:76-107` |
| H12 | 迁移文件必须是 LF，有编译期门禁 | `crates/infra/tests/migration_lf_test.rs` |
| H13 | `clipboard_records` 的行**从不物理删除**；用户删除与 TTL 过期清理调的是同一个 `soft_delete`、写同一个 `deleted_at`，**没有标记可区分** | `crates/service/src/ttl.rs:108-115`；`sqlite_repos.rs:225-235`；全仓库没有 `DELETE FROM clipboard_records` |

## 3. 架构设计

### 3.1 分层与改动点

中枢是既有工程，分层不变（`gateway` → `service` → `domain` trait ← `infra`）。本次只做**精准修改**：

| 层 | 文件 | 改动 |
| --- | --- | --- |
| domain | `crates/domain/src/clipboard.rs` | 新增 `is_valid_content_key(&str) -> bool`（64 位小写十六进制）与 `DeletedKey` |
| domain | `crates/domain/src/traits.rs` | `ClipboardRepo` 新增 5 个带默认实现的方法（见 §3.2） |
| infra | `crates/infra/src/sqlite_repos.rs` | 实现 5 个方法 |
| infra | `migrations/0011_clipboard_content_key_index.sql` | 内容键的部分索引（LF） |
| infra | `migrations/0012_clipboard_user_deleted.sql` | 列 `user_deleted` 与删除流的部分索引（LF） |
| service | `crates/service/src/sync.rs` | `PushClipReq.content_key`；`SyncError` 增 `ContentKeyInvalid` / `NotFound`；`handle_pin` / `handle_delete` 改为按内容键；新增 `favorites_snapshot`（含删除流） |
| gateway | `crates/gateway/src/bridge.rs` | `handle_push` 读 `dedup_hash`；`PIN` / `DELETE` 应答回显 `record_id`、区分 `NOT_FOUND` 与 `INTERNAL`；新增 `FAVORITES_QUERY` 分支；`LanBroadcaster` 实现 `broadcast_pin` 与 `broadcast_delete` |

依赖方向不变：`bridge` 只调 `SyncService`，不碰 `sqlx`；`SyncService` 只依赖 `ClipboardRepo` / `BlobRepo` / `Broadcaster` trait。

### 3.2 接口设计

```rust
// domain/src/clipboard.rs
pub fn is_valid_content_key(s: &str) -> bool;   // ^[0-9a-f]{64}$
pub struct DeletedKey { pub record_id: String, pub deleted_at: i64 }

// domain/src/traits.rs —— ClipboardRepo 新增（默认实现 = 「没有匹配」，现有测试替身无需改动即可编译）
async fn pin_by_content_key(&self, key: &str, pinned: bool) -> DomainResult<usize>;
async fn soft_delete_by_content_key(&self, key: &str) -> DomainResult<Vec<ClipboardRecord>>;
async fn pinned_content_keys(&self) -> DomainResult<Vec<String>>;
async fn live_content_keys(&self, keys: &[String]) -> DomainResult<Vec<String>>;
async fn user_deleted_since(&self, since: i64) -> DomainResult<Vec<DeletedKey>>;

// service/src/sync.rs
pub struct PushClipReq { /* 既有字段 */ pub content_key: Option<String> }
pub enum SyncError { Domain(..), Storage(..), ContentKeyInvalid(String), NotFound(String) }
pub struct FavoritesSnapshot {
    pub pinned: Vec<String>,
    pub missing: Vec<String>,
    pub deleted: Vec<DeletedKey>,
    pub deleted_cursor: i64,
}

impl SyncService {
    pub async fn handle_pin_by_key(&self, key: &str, pinned: bool, source_device: &str) -> Result<(), SyncError>;
    pub async fn handle_delete_by_key(&self, key: &str, source_device: &str) -> Result<(), SyncError>;
    pub async fn favorites_snapshot(&self, requested: &[String], deleted_since: i64) -> Result<FavoritesSnapshot, SyncError>;
}
```

设计取舍：

- **按内容键的方法是新名字**（`pin_by_content_key`），不改动既有的 `pin(id)` / `soft_delete(id)`——REST 与仪表板测试仍按 UUID 走，TTL 清理也继续用 `soft_delete(id)`。桥接层改调新方法后，旧的 `SyncService::handle_pin` / `handle_delete`（按 UUID）没有调用方，随即删除，不留死代码。
- **默认实现返回「没有匹配」**：`ClipboardRepo` 在仓库里有 13 处实现——`SqliteClipboardRepo`（真实实现）、`traits.rs` 里的 `DummyClipboardRepo`（trait 自带的文档替身）与 11 个测试替身（`api` 6、`gateway` 2、`service` 3）。默认实现让它们原样编译；只有验证新行为的测试才扩展替身（`bridge_test.rs` 与 `sync_test.rs` 的 `InMemClipRepo`）。沿用 `Broadcaster::broadcast_pin` 当年「默认空实现」的做法（H7）。
- **用一列 `user_deleted` 区分用户删除与过期清理**：两者都调 `soft_delete` 写同一个 `deleted_at`（H13）。只有 `soft_delete_by_content_key` 置这个标记，TTL 清理不置——于是过期内容不会借删除流在各设备上消失，清理语义不变。
- **对账快照放在 `SyncService`** 而不是新建服务：它只读、只有三个查询，新建 `FavoritesService` 需要改 `GatewayBus::new` 的签名，连带 `main.rs` 与每个测试夹具。100 行能解决的不拆成 5 个文件。

### 3.3 数据

- 不改既有列的含义之外的东西。`dedup_hash` 的语义从「中枢自算的去重键」变为「客户端上报的内容键」；对不带该键的推送保持旧算法（协议契约 §2）。
- 新增两个迁移（LF）：

```sql
-- 0011_clipboard_content_key_index.sql
-- 内容键查找：PIN / DELETE / 收藏清单都按 dedup_hash 解析在世记录。
CREATE INDEX IF NOT EXISTS idx_clipboard_dedup_hash
    ON clipboard_records(dedup_hash)
    WHERE deleted_at IS NULL;
```

```sql
-- 0012_clipboard_user_deleted.sql
-- 区分「用户删除」与「过期清理」：只有用户删除进入对账的删除流。
ALTER TABLE clipboard_records ADD COLUMN user_deleted INTEGER NOT NULL DEFAULT 0;
CREATE INDEX IF NOT EXISTS idx_clipboard_user_deleted
    ON clipboard_records(deleted_at)
    WHERE user_deleted = 1;
```

- 不回填、不迁移存量数据（PRD §4「数据迁移」）。存量软删行（过期清理、仪表板删除）的 `user_deleted` 取默认值 0，不会进入删除流。

### 3.4 关键流程

**PUSH_CLIP 带内容键**：`bridge.handle_push` 读 `dedup_hash` → `PushClipReq.content_key` → `SyncService::handle_push` 校验：合法则原样作为记录的 `dedup_hash`；非法返回 `ContentKeyInvalid`，桥接层回 `ERROR SCHEMA_INVALID`，不落库不广播。

**PIN 按内容键**：校验格式 → `pin_by_content_key`（一条 `UPDATE … WHERE dedup_hash = ? AND deleted_at IS NULL`）→ 影响行数 0 → `NotFound` → `ACK{accepted:false, code:NOT_FOUND, record_id, reason}`；否则 `ACK{accepted:true, record_id}` + `broadcast_pin(key, pinned, source_device)`。`server_ts` 不变。

**DELETE 按内容键**：校验 → `soft_delete_by_content_key`（事务内：先 `SELECT` 在世记录，再逐条写 `deleted_at`、`pinned = 0`、`user_deleted = 1`）→ 空则 `NotFound`；否则对每条记录的 `blob_storage_key` 调 `storage.decr_ref`（E18）→ `ACK{accepted:true, record_id}` + `broadcast_delete(key, source_device)`。

**FAVORITES_QUERY**：`keys` 必须是字符串数组（否则 `SCHEMA_INVALID`）；`deleted_since` 缺省按 0 → `favorites_snapshot`：`pinned = pinned_content_keys()`，`missing = requested − live_content_keys(requested)`，`deleted = user_deleted_since(deleted_since)`（按 `deleted_at >= deleted_since`），`deleted_cursor = max(deleted 里的 deleted_at, deleted_since)` → `FAVORITES_SNAPSHOT{pinned, missing, deleted, deleted_cursor}`，`ts` 回显请求的 `ts`。

**BROADCAST_PIN / BROADCAST_DELETE**：`LanBroadcaster` 复用既有的 `BroadcastJob::Notice(Envelope)`——写任务原样封存，且**不推进水位**（它们不是内容时间线上的事件）。两条都是「除发起设备之外的所有在线设备」。

### 3.5 并发、幂等与失败

- 每条连接的业务帧由读任务顺序处理（`connection.rs:237`），同一设备的 PIN / DELETE 天然串行；不同设备并发操作由 SQLite 的写锁串行化，**后写者胜**即 PRD AS-3——对删除同样适用（ARCH-AS-16）。
- `PIN` / `DELETE` 幂等：重复发送同一状态结果不变；重复的 DELETE 得到 `NOT_FOUND`，客户端视为已成立。
- 快照的三个查询不在同一事务内：并发修改可能让 `pinned`、`missing`、`deleted` 有瞬时不一致，但不会互相矛盾到让客户端误判；删除流的边界用 `>=`，最坏情况是边界那一条在下次对账重复出现，而客户端的删除是幂等的。
- 存储失败一律回 `ACK{accepted:false, code:INTERNAL}` 或 `ERROR INTERNAL`，不断连。

## 4. 架构图

### 4.1 组件图

```plantuml
@startuml
title 收藏 · 中枢组件（依赖方向：外层 → 内层）
skinparam packageStyle rectangle
package "crates/gateway" {
  [bridge.rs\nGatewayBus::handle\nPUSH_CLIP / PIN / DELETE / FAVORITES_QUERY] as Bus
  [bridge.rs\nLanBroadcaster\nbroadcast_clip / broadcast_pin / broadcast_delete] as Lan
  [connection.rs\nBROADCAST_CLIP 封存 / Notice 封存] as Conn
}
package "crates/service" {
  [SyncService\nhandle_push\nhandle_pin_by_key\nhandle_delete_by_key\nfavorites_snapshot] as Sync
  [StorageService\ndecr_ref] as Storage
  [TtlService\nsoft_delete(id)，不置 user_deleted] as Ttl
}
package "crates/domain" {
  [ClipboardRepo (trait)\npin_by_content_key\nsoft_delete_by_content_key\npinned_content_keys\nlive_content_keys\nuser_deleted_since] as Repo
  [Broadcaster (trait)\nbroadcast_clip / broadcast_pin / broadcast_delete] as BC
  [clipboard.rs\nis_valid_content_key / DeletedKey] as Dom
}
package "crates/infra" {
  [SqliteClipboardRepo] as Sqlite
  [migrations/0011\nidx_clipboard_dedup_hash] as Mig1
  [migrations/0012\nuser_deleted / idx_clipboard_user_deleted] as Mig2
}
Bus --> Sync
Bus --> Dom
Sync --> Repo
Sync --> Storage
Sync --> BC
Ttl --> Repo
BC <|.. Lan
Conn <.. Lan
Repo <|.. Sqlite
Sqlite --> Mig1
Sqlite --> Mig2
@enduml
```

### 4.2 时序图

```plantuml
@startuml
title 收藏 · 中枢时序（按内容键，收藏与删除对称）
participant "设备 A" as A
participant "gateway::bridge" as G
participant "SyncService" as S
participant "ClipboardRepo" as R
participant "LanBroadcaster" as B
participant "设备 B（在线）" as Bdev

== PUSH_CLIP 带内容键 ==
A -> G : PUSH_CLIP{type, payload, client_ts, dedup_hash=K}
G -> S : handle_push(content_key=Some(K))
S -> S : is_valid_content_key(K)
alt 合法
  S -> R : append(record{dedup_hash: K})
  S -> B : broadcast_clip(record, exclude=A)
  B -->> Bdev : BROADCAST_CLIP{dedup_hash: K, pinned: false}
  S --> G : AckPayload{accepted, server_ts, record_id(uuid)}
  G --> A : ACK{server_ts, record_id, accepted}  (ts 回显)
else 非法
  S --> G : Err(ContentKeyInvalid)
  G --> A : ERROR{code: SCHEMA_INVALID, fatal: false}
end

== PIN 按内容键 + 广播 ==
A -> G : PIN{record_id: K, pinned: true}
G -> S : handle_pin_by_key(K, true, A)
S -> R : pin_by_content_key(K, true)
alt 影响行数 > 0
  S -> B : broadcast_pin(K, true, exclude=A)
  B -->> Bdev : BROADCAST_PIN{record_id: K, pinned: true, server_ts, by_device: A}
  S --> G : Ok(())
  G --> A : ACK{accepted: true, record_id: K}
else 影响行数 = 0
  S --> G : Err(NotFound(K))
  G --> A : ACK{accepted: false, code: NOT_FOUND, record_id: K}
end

== DELETE 按内容键 + 广播 ==
A -> G : DELETE{record_id: K}
G -> S : handle_delete_by_key(K, A)
S -> R : soft_delete_by_content_key(K)
S -> S : 逐条 decr_ref(blob_storage_key)
alt 有在世记录
  S -> B : broadcast_delete(K, exclude=A)
  B -->> Bdev : BROADCAST_DELETE{record_id: K, server_ts, by_device: A}
  S --> G : Ok(())
  G --> A : ACK{accepted: true, record_id: K}
else 没有
  S --> G : Err(NotFound(K))
  G --> A : ACK{accepted: false, code: NOT_FOUND, record_id: K}
end

== 重连对账（设备 B 离线期间错过了上面的 PIN 与 DELETE）==
Bdev -> G : FAVORITES_QUERY{keys: [K, …], deleted_since: 游标}
G -> S : favorites_snapshot(keys, deleted_since)
S -> R : pinned_content_keys() / live_content_keys(keys)\nuser_deleted_since(deleted_since)
S --> G : FavoritesSnapshot{pinned, missing, deleted, deleted_cursor}
G --> Bdev : FAVORITES_SNAPSHOT{pinned, missing, deleted, deleted_cursor}  (ts 回显)
@enduml
```

### 4.3 部署图

```plantuml
@startuml
title 收藏 · 中枢部署（fnOS / NAS）
node " fnOS / NAS " {
  node "qcopy-hub 容器" {
    component "LAN 网关 :9443\nAUTH 后会话密钥封存\n（无 TLS，加密在会话层）" as LAN
    component "REST :19444\n仪表板 / 文件传输" as REST
    component "SyncService / ReplayService / TtlService" as SVC
  }
  database "SQLite\nclipboard_records\n(idx_clipboard_dedup_hash, user_deleted)" as DB
  folder "blob 目录\n(内容寻址)" as BLOB
}
cloud "设备 A / B / …" as Dev
cloud "仪表板 (Vue)" as Dash
Dev --> LAN : PUSH_CLIP / PIN / DELETE / FAVORITES_QUERY\nBROADCAST_CLIP / BROADCAST_PIN / BROADCAST_DELETE\nFAVORITES_SNAPSHOT
Dash --> REST
LAN --> SVC
REST --> SVC
SVC --> DB
SVC --> BLOB
@enduml
```

## 5. 任务拆分

任务编号在全迭代内唯一：中枢 T-1 至 T-4；内核 T-5 至 T-8；应用 T-9 至 T-18（见 `arch-client-favorites-2026-12.md`）。验收标准的「验证端」含中枢的条目，在中枢侧的责任分配如下。每条 `acceptance_checklist` 的 `criterion` 是 PRD 原文（逐字），括号里注明中枢侧负责什么。

### T-1 内容键入库与校验

- `task_name`: 收藏
- `module`: `crates/domain/src/clipboard.rs + crates/service/src/sync.rs + crates/gateway/src/bridge.rs + migrations/0011_clipboard_content_key_index.sql`
- `stack`: rust
- `responsibility`: 推送携带的内容键经格式校验后原样入库，并建索引供按键查找
- `interfaces`:
  - `qcopy_domain::clipboard::is_valid_content_key` — `fn(&str) -> bool`
  - `PushClipReq.content_key` — `Option<String>`
  - `SyncError::ContentKeyInvalid` — `String`
- `dependencies`: 无（跨栈：客户端 T-5 / T-10 依赖本任务产出的契约，契约文档已随架构发布）
- `protocol_affected`: `PUSH_CLIP`、`BROADCAST_CLIP`、`ERROR`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T1-1` — **Given** 中枢收到 `dedup_hash` 不是 64 位小写十六进制的推送帧；**When** 中枢处理它；**Then** 回 `SCHEMA_INVALID`，不落库
    - source: PRD §5 AC-19
    - verification: `cargo test -p qcopy-gateway --test bridge_test push_with_invalid_content_key_answers_schema_invalid_and_persists_nothing`（断言应答为 `ERROR SCHEMA_INVALID fatal:false`、仓库记录数为 0、对端邮箱无广播）；`cargo test -p qcopy-service --test sync_test handle_push_rejects_malformed_content_key`
    - status: pending
  - `AC-T1-2` — **Given** 用户在中枢上有 5 条收藏、并删除过 2 条内容；**When** 一台新设备完成配对并全量同步；**Then** 这 5 条内容在该设备上都显示为已收藏，删除过的 2 条不出现（**中枢侧**：回放帧携带内容键与 `pinned`，且不含已软删记录）
    - source: PRD §5 AC-17
    - verification: `cargo test -p qcopy-gateway --test bridge_test push_with_content_key_broadcasts_that_key`；`cargo test -p qcopy-service --test replay_test replay_carries_content_key_and_pinned_and_skips_soft_deleted`
    - status: pending
- `data_models`: `ClipboardRecord.dedup_hash` — 语义变为内容键
- `principle_check`: SRP：只负责「键的校验与保存」｜DIP：校验是纯函数，落库经 trait｜OCP：不改既有分发分支，只在 `handle_push` 内多一步｜精准修改：四个文件

### T-2 PIN / DELETE 按内容键解析

- `task_name`: 收藏
- `module`: `crates/domain/src/traits.rs + crates/infra/src/sqlite_repos.rs + crates/service/src/sync.rs + crates/gateway/src/bridge.rs + migrations/0012_clipboard_user_deleted.sql`
- `stack`: rust
- `responsibility`: PIN 与 DELETE 以内容键解析所有在世记录并如实应答，删除留下「用户删除」标记
- `interfaces`:
  - `ClipboardRepo::pin_by_content_key` — `async fn(&self, &str, bool) -> DomainResult<usize>`
  - `ClipboardRepo::soft_delete_by_content_key` — `async fn(&self, &str) -> DomainResult<Vec<ClipboardRecord>>`
  - `SyncService::handle_pin_by_key` — `async fn(&self, &str, bool, &str) -> Result<(), SyncError>`
  - `SyncService::handle_delete_by_key` — `async fn(&self, &str, &str) -> Result<(), SyncError>`
  - `SyncError::NotFound` — `String`
- `dependencies`: T-1（记录上已有内容键）
- `protocol_affected`: `PIN`、`DELETE`、`ACK`、`ERROR`
- `说明`: H5a 列出的四个既有测试断言的是按 UUID 的旧路径，随旧路径一并改写为按内容键（「删除释放引用计数」的断言搬到 `handle_delete_by_key` 上）。广播本身在 T-3 验证
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T2-1` — **Given** 设备 A 已配对在线，历史里有它自己复制的一条文本；**When** 用户在聊天页对该条目点「收藏」；**Then** 中枢对应记录为已收藏，ACK 为 `accepted: true`（**中枢侧**：按内容键命中并置位）
    - source: PRD §5 AC-1
    - verification: `cargo test -p qcopy-gateway --test bridge_test pin_by_content_key_marks_matching_records_and_echoes_the_key`
    - status: pending
  - `AC-T2-2` — **Given** 设备 A 收到过设备 B 推送的一条文件；**When** A 对该条目点「收藏」；**Then** 中枢对应记录为已收藏（**中枢侧**：对其他设备推送的记录同样按键命中）
    - source: PRD §5 AC-2
    - verification: `cargo test -p qcopy-gateway --test bridge_test pin_by_content_key_hits_a_record_pushed_by_another_device`
    - status: pending
  - `AC-T2-3` — **Given** 设备 A 已配对在线，本地持有一条内容；**When** A 删除它且撤销窗口结束；**Then** 中枢上所有内容键与之相同的记录均为软删除，ACK 为 `accepted: true`
    - source: PRD §5 AC-3
    - verification: `cargo test -p qcopy-gateway --test bridge_test delete_by_content_key_soft_deletes_matching_records_and_acks_true`（匹配的记录都带上 `deleted_at`、`pinned = 0` 与 `user_deleted = 1`）
    - status: pending
  - `AC-T2-4` — **Given** 中枢上已没有该记录（已过期、已删除，或属于修复前的存量数据）；**When** 用户收藏它；**Then** 中枢回 `NOT_FOUND`；本地显示为已收藏并带「仅本机收藏」提示；重启应用后仍是已收藏（**中枢侧**：对没有在世记录的键回 `ACK{accepted: false, code: NOT_FOUND}` 并回显该键）
    - source: PRD §5 AC-4
    - verification: `cargo test -p qcopy-gateway --test bridge_test pin_or_delete_with_unknown_content_key_acks_not_found_with_the_key`
    - status: pending
  - `AC-T2-5` — **Given** A、B 对同一条内容先后做了相反操作；**When** 两者都在线且对账完成；**Then** 中枢、A、B 三处状态一致，且等于最后到达中枢的那个状态（**中枢侧**：按到达顺序后写者胜）
    - source: PRD §5 AC-11
    - verification: `cargo test -p qcopy-service --test sync_test last_pin_arrival_wins`（两种次序各验一次）
    - status: pending
  - `AC-T2-6` — **Given** 设备离线期间收藏了 2 条、取消了 1 条；**When** 设备重连；**Then** 中枢上这 3 条记录的状态与本地一致；随后的对账不改变本地状态（**中枢侧**：`pinned: false` 的 PIN 同样按内容键生效）
    - source: PRD §5 AC-6
    - verification: `cargo test -p qcopy-service --test sync_test pin_by_content_key_applies_unpin_as_well`（同一键先收藏后取消，记录最终未收藏；随后的收藏快照里没有它）
    - status: pending
  - `AC-T2-7` — **Given** A 离线期间收藏了 X（待补发），期间 B 取消了 X；**When** A 重连；**Then** A 先补发、后对账，最终 X 在中枢、A、B 上都是已收藏（**中枢侧**：迟到的收藏照常生效，随后的快照里有 X）
    - source: PRD §5 AC-10
    - verification: 与 `AC-T2-5` 共用 `last_pin_arrival_wins`（「先取消、后收藏」的次序即本条）
    - status: pending
  - `AC-T2-8` — 两台设备复制过同一内容后删除：一台设备删除该内容，中枢上两条记录都软删除；各自引用的文件存储引用计数按记录逐条释放
    - source: PRD §8 E18
    - verification: `cargo test -p qcopy-gateway --test bridge_test delete_by_content_key_soft_deletes_every_match_and_releases_each_blob_ref`（两条同键记录都带 `deleted_at`；替身 `BlobRepo` 记到两次 `decr_ref`）
    - status: pending
  - `AC-T2-9` — 收藏一条文件而中枢上的文件已被清理：收藏照常成立（收藏的是记录，不是文件本体）；下载失败的提示维持现状
    - source: PRD §8 E12
    - verification: `cargo test -p qcopy-gateway --test bridge_test pin_still_applies_when_the_blob_is_gone`（记录的 `blob_storage_key` 指向不存在的对象，PIN 仍回 `accepted: true` 且记录 `pinned = 1`）；「下载失败的提示」是客户端现状，本迭代不改
    - status: pending
  - `AC-T2-10` — 修复前由本机复制的存量内容：中枢上仍按旧算法存键，收藏时回 `NOT_FOUND`，按「仅本机收藏」处理。不做兼容，不回填
    - source: PRD §8 E13；§4 数据迁移
    - verification: 与 `AC-T2-4` 共用 `pin_or_delete_with_unknown_content_key_acks_not_found_with_the_key`；迁移 `0011`、`0012` 不含任何 `UPDATE`（`cargo test -p qcopy-infra --test migration_lf_test` 保持通过）
    - status: pending
  - `AC-T2-11` — **Given** 设备离线期间删除了 2 条内容；**When** 设备重连；**Then** 中枢上这 2 条记录均为软删除，其他在线设备随之移除（**中枢侧**：补发到达的 DELETE 照常按键生效并标记为用户删除；广播在 AC-T3-2 验证）
    - source: PRD §5 AC-24
    - verification: `cargo test -p qcopy-gateway --test bridge_test resent_delete_soft_deletes_and_marks_user_deleted`（两条记录都带 `deleted_at` 与 `user_deleted = 1`，ACK 均为 `accepted: true`；迁移后的库才有这一列）
    - status: pending
- `data_models`: `SyncError{NotFound(String)}`；`ACK{accepted, code, record_id, reason}`；`clipboard_records.user_deleted` — 0 = 过期清理或仪表板删除，1 = 用户删除
- `principle_check`: SRP：解析与落库在 service，SQL 在 infra，应答形状在 gateway｜LSP：`SqliteClipboardRepo` 与内存替身可互换｜ISP：5 个窄方法，不造万能接口｜简洁优先：删除无调用方的按 UUID 旧路径

### T-3 收藏与删除变更广播

- `task_name`: 收藏
- `module`: `crates/gateway/src/bridge.rs`
- `stack`: rust
- `responsibility`: 收藏与删除的变更实时推送给除发起设备之外的在线设备
- `interfaces`:
  - `Broadcaster::broadcast_pin` — `async fn(&self, id: &str, pinned: bool, exclude_device: &str)`（签名不变，`id` 为内容键）
  - `Broadcaster::broadcast_delete` — `async fn(&self, id: &str, exclude_device: &str)`（签名不变，`id` 为内容键）
- `dependencies`: T-2
- `protocol_affected`: `BROADCAST_PIN`、`BROADCAST_DELETE`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T3-1` — **Given** A、B 都在线且都持有同一条内容；**When** A 收藏它；**Then** B 不做任何操作即显示为已收藏（**中枢侧**：B 收到 `BROADCAST_PIN{record_id, pinned, server_ts, by_device}`，A 自己收不到）
    - source: PRD §5 AC-7
    - verification: `cargo test -p qcopy-gateway --test bridge_test pin_fans_out_broadcast_pin_to_other_devices_only`
    - status: pending
  - `AC-T3-2` — **Given** A、B 都在线且都持有同一条内容，B 上已收藏；**When** A 删除它且撤销窗口结束；**Then** B 不做任何操作即不再显示该内容，收藏也随之消失（**中枢侧**：向除 A 外的在线设备发 `BROADCAST_DELETE{record_id, server_ts, by_device}`，A 自己收不到）
    - source: PRD §5 AC-23
    - verification: `cargo test -p qcopy-gateway --test bridge_test delete_fans_out_broadcast_delete_to_other_devices_only`（B 的邮箱收到一条 `BROADCAST_DELETE`，`record_id` 为内容键、`by_device` 为 A；A 的邮箱没有）
    - status: pending
- `principle_check`: SRP：只实现两个 trait 方法｜OCP：复用既有 `BroadcastJob::Notice`，不新增 job 类型｜LSP：`LanBroadcaster` 可被测试替身替换

### T-4 对账快照

- `task_name`: 收藏
- `module`: `crates/domain/src/traits.rs + crates/infra/src/sqlite_repos.rs + crates/service/src/sync.rs + crates/gateway/src/bridge.rs`
- `stack`: rust
- `responsibility`: 应答对账快照——`pinned` 全集、`missing` 子集与上次对账以来的用户删除
- `interfaces`:
  - `ClipboardRepo::pinned_content_keys` — `async fn(&self) -> DomainResult<Vec<String>>`
  - `ClipboardRepo::live_content_keys` — `async fn(&self, &[String]) -> DomainResult<Vec<String>>`
  - `ClipboardRepo::user_deleted_since` — `async fn(&self, i64) -> DomainResult<Vec<DeletedKey>>`
  - `DeletedKey { record_id: String, deleted_at: i64 }`
  - `SyncService::favorites_snapshot` — `async fn(&self, &[String], i64) -> Result<FavoritesSnapshot, SyncError>`
  - `FavoritesSnapshot { pinned: Vec<String>, missing: Vec<String>, deleted: Vec<DeletedKey>, deleted_cursor: i64 }`
- `dependencies`: T-3（`bridge.rs` 与 `bridge_test.rs` 是同一批文件，串行以免合并冲突；T-3 已传递依赖 T-1、T-2）
- `protocol_affected`: `FAVORITES_QUERY`、`FAVORITES_SNAPSHOT`、`ERROR`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T4-1` — **Given** B 离线期间 A 收藏了 3 条、取消了 1 条（B 本地都持有这 4 条）；**When** B 重连；**Then** B 本地这 4 条的状态与中枢一致（**中枢侧**：快照如实反映当前收藏集合）
    - source: PRD §5 AC-8
    - verification: `cargo test -p qcopy-gateway --test bridge_test favorites_query_returns_current_pinned_set`
    - status: pending
  - `AC-T4-2` — **Given** B 本地持有一条未收藏内容，A 收藏了它而 B 当时离线；**When** B 重连；**Then** B 显示为已收藏（**中枢侧**：该键出现在 `pinned` 中）
    - source: PRD §5 AC-9
    - verification: `cargo test -p qcopy-service --test sync_test favorites_snapshot_lists_keys_pinned_meanwhile`
    - status: pending
  - `AC-T4-3` — 快照规模与「中枢收藏数 + 请求键数 + 上次对账以来的用户删除数」成正比，与历史总量无关；已软删记录的键不出现在 `pinned` 里
    - source: PRD §4 性能
    - verification: `cargo test -p qcopy-infra --test sqlite_repos_test pinned_content_keys_excludes_soft_deleted_and_is_distinct`（先写入 1000 条未收藏记录与若干软删记录，断言查询只返回去重后的收藏键）
    - status: pending
  - `AC-T4-4` — **Given** B 离线期间 A 删除了 X，B 本地持有 X；**When** B 重连；**Then** B 本地不再显示 X（**中枢侧**：快照的 `deleted` 里有 X 的键，并给出新的 `deleted_cursor`）
    - source: PRD §5 AC-25
    - verification: `cargo test -p qcopy-service --test sync_test favorites_snapshot_lists_user_deletes_since_cursor`（先删除一条、再以它的 `deleted_at` 作游标，断言只返回游标及之后的删除，`deleted_cursor` 取最大值）
    - status: pending
  - `AC-T4-5` — 删除的内容在其他设备上：本机删除并软删除成功后，在线的其他设备自动移除该内容，收藏随之消失；离线的设备在下次对账时移除（**中枢侧**：用户删除进快照的 `deleted`，过期清理的不进）
    - source: PRD §8 E17
    - verification: `cargo test -p qcopy-infra --test sqlite_repos_test user_deleted_since_excludes_ttl_sweeps`（一条经 `soft_delete_by_content_key` 删除、一条经 `soft_delete(id)` 清掉，只有前者被返回）
    - status: pending
- `data_models`: `DeletedKey{record_id, deleted_at}`；`FavoritesSnapshot{pinned, missing, deleted, deleted_cursor}`
- `principle_check`: SRP：只读查询｜DIP：经 trait｜ISP：三个窄查询方法｜简洁优先：放进 `SyncService`，不新增服务与装配

## 6. 任务依赖图

```json
{ "T-1": [], "T-2": ["T-1"], "T-3": ["T-2"], "T-4": ["T-3"] }
```

无环，四个任务串成一条链——T-3 与 T-4 都要改 `bridge.rs` 并在 `bridge_test.rs` 里追加用例，并行会在合并时冲突。跨栈：客户端的内核 T-5 / T-6 / T-7 与应用 T-10 至 T-13 依赖本方案与协议契约，**契约文档随架构一并发布**即为对接依据，不要求中枢先合并。

## 7. SOLID 自检

- [x] SRP：T-1 键的校验与保存；T-2 按键解析与删除标记；T-3 广播；T-4 对账快照——各自一句话可述
- [x] LSP：`ClipboardRepo` 的 SQLite 实现与内存替身互换；`LanBroadcaster` 可被替身替换
- [x] DIP：`domain` 只依赖 `async_trait` / `serde` / `chrono` / `uuid`；`SyncService` 只依赖 trait；`bridge` 不碰 `sqlx`
- [x] ISP：新增的 5 个仓储方法职责单一；沿用既有 `Broadcaster`，不造万能接口
- [x] LoD：`bridge → SyncService → ClipboardRepo / StorageService`，无跨层跳调
- [x] OCP：新增帧 = `GatewayBus::handle` 增一个 match 分支 + 一个处理方法；既有分支的形状不变
- [x] 简洁优先：不新增 crate / service / 结构体装配；两个迁移、两个索引、一列
- [x] 精准修改：七个既有文件 + 两个迁移文件，`task.module` 边界精确

三大编码原则：编码前思考（协议层取舍见契约 §9）；简洁优先（见上）；精准修改（见上）。

## 8. 测试策略

- 惯例沿用 `crates/gateway/tests/bridge_test.rs`：真实 `SyncService` + 内存 `InMemClipRepo`，`envelope(kind, payload)` 构造请求，`bus.handle("d1", env).await` 取应答，`connect(&registry, "d2")` 拿对端邮箱验证广播。
- 中枢侧的跨设备验收（AC-7 至 AC-11、AC-17、AC-23 至 AC-25）在真机发版前只能靠这些测试与客户端的测试替身；真机验收要等用户发版之后（PRD §9）。
- 每个任务先写失败测试（`cargo test` 红）再实现（绿）；迁移文件过 `migration_lf_test`。

## 9. 假设清单

已由用户确认（2026-12-04 架构确认门）：AS-3（最后到达中枢者胜）、ARCH-AS-1（复用 `dedup_hash` 列）、ARCH-AS-2（对账两段式）、ARCH-AS-3（`ts` 回显关联）、ARCH-AS-4（不做能力协商）、ARCH-AS-5（发射 `BROADCAST_DELETE`）、ARCH-AS-6（键格式校验的范围）、ARCH-AS-7（契约只落客户端仓库）、ARCH-AS-8（删除无调用方的按 UUID 旧方法）。

沿用 PRD 的待确认项（2026-12-05 用户在确认门说「下一步」后按推荐推进，未逐条确认）：

- AS-12 中枢仓库走与客户端相同的 release 分支 + worktree + PR 流程，不打 tag、不装机。替代：迭代结束时由用户打 tag 发版。

本方案新增（同样按推荐推进，未逐条确认；见协议契约 §9）：

- ARCH-AS-14：离线设备重连后补齐删除——对账快照带「上次对账以来用户删除的键」，中枢用新列 `user_deleted` 区分用户删除与过期清理。替代：不补齐；或由中枢按设备水位主动补推删除；或过期清理也进删除流。
- ARCH-AS-15：仪表板 REST 删除不置 `user_deleted`、不广播（现状：仪表板删除从不传播到设备）。替代：REST 删除也传播。
- ARCH-AS-16：冲突规则对删除同样适用——A 离线删除了 X（待发）期间 B 复制了同一内容，A 重连后 X 在中枢、A、B 三处都被删除。替代：保护更新的副本（与 AS-3 相悖）。
