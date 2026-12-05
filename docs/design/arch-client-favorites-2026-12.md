# 收藏 · 客户端技术方案（2026-12）

- 角色：Flutter 架构师
- 输入：`docs/design/prd-favorites-2026-12.md`（PRD）；`docs/design/ui-favorites-2026-12.md`（UI 设计）；模块名「收藏」；协议契约 `docs/design/protocol-favorites-2026-12.md`（对接依据）；中枢方案 `docs/design/arch-hub-favorites-2026-12.md`
- 工程：`packages/qcopy_sync`（内核，Dart 包）+ `apps/qcopy_app`（应用）
- 状态：**草案，待架构确认门**。「现状」均读自源码并标注位置；验收标准初始状态一律 `pending`
- 接续：「已收藏」提升为导航栏顶层项与收藏页（PRD P0-9）已在工作区实现并通过测试、**尚未提交**，本方案把它登记为 T-17
- 修订：2026-12-04 架构确认门——用户决定删除与收藏对称（离线补发 + 跨设备广播）。删除有了持久化的待发队列与本地优先用例 `RemoveItem`；补发与对账合并为 `OutboxSync`，他机的收藏变更与删除由 `RemoteChangeHandler` 处理

---

## 1. 目标与范围

把收藏做成**本地优先、跨设备收敛**的功能，并让删除与它对称（PRD P0-1 至 P0-8 的客户端部分）：

1. 点击即本地生效并持久化；联网后补发（P0-2）。
2. 实时广播 + 重连对账（P0-3）。
3. 多界面状态一致（P0-4）；收藏不被挤出列表（P0-5）。
4. 文案图标统一（P0-6）；手机端筛选（P0-7）。
5. 删除与收藏对称（P0-8，2026-12-04 用户决定）：离线删除进待发队列、联网补发；他机的删除实时移除，离线期间错过的在重连对账时补齐。

**不做**：旧客户端与存量数据的兼容与回填、按收藏时间排序、分组 / 标签、仪表板删除的传播。

## 2. 现状与缺口（证据）

| # | 事实 | 位置 |
| --- | --- | --- |
| C1 | `PushClipPayload` **本来就有** `dedup_hash`，发送方也一直在填（`sha256(内容)`）；是 `LanWireCodec` 出站时**故意丢弃** | `packages/qcopy_sync/lib/data/models/messages/push_clip_payload.dart:38-40`；`data/transport/lan_wire_codec.dart:106-108`；`apps/qcopy_app/lib/services/clipboard_watcher.dart:210-216`；`domain/usecases/send_clip.dart:217-223` |
| C2 | 入站 `BROADCAST_CLIP` 透传 `dedup_hash`（接收设备的本地键即中枢自算的键），但**丢掉 `pinned`**；模型里也没有这个字段 | `lan_wire_codec.dart:32-35, 202`；`broadcast_clip_payload.dart:13-53` |
| C3 | 同一条内容：来源设备的本地键是内容哈希，接收设备的本地键是中枢自算的键——**两端键不同** | `intake-favorites-2026-12.md` §4 G1 的标识 B / C；`services/broadcast_handler.dart:364-367` |
| C4 | `AckPayload` 没有 `record_id`；编解码器给 PIN / DELETE 的应答补 `server_ts: 0` | `data/models/messages/ack_payload.dart:12-37`；`lan_wire_codec.dart:223-236` |
| C5 | 推送用例发出后，把流里**下一个** ACK / ERROR 当作自己的应答——没有按请求关联 | `packages/qcopy_sync/lib/domain/usecases/push_clip.dart:153-166` |
| C6 | 收藏是「先发中枢、失败即返回」，三个界面的 notifier 原样不动 | `apps/qcopy_app/lib/domain/usecases/pin_item.dart:76-99`；`features/assistant/assistant_providers.dart:414-430`；`features/files/file_list_providers.dart:635-655`；`features/history/popup/history_popup_providers.dart:235-255` |
| C7 | 控制帧没有离线队列，离线即抛 `OFFLINE` | `apps/qcopy_app/lib/services/sync_session.dart:322-335` |
| C8 | 三个界面各持一份 items；账本的变更流只在**新内容落地**时发事件，收藏变更不发 | `services/clip_ledger.dart:42-69`；三个 notifier 的 `build()` 各自 `getRecent(200)` 并只订阅该流 |
| C9 | `getRecent(limit)` 是 `ORDER BY server_ts DESC LIMIT n`，不给收藏留位置；三处加载上限均为 200；收藏的本地镜像靠扫描最近 200 行 | `packages/qcopy_sync/lib/data/datasources/local_store.dart:314-322`；`pin_item.dart:104-115` |
| C10 | 本地库 schema v2；`recent_items` 以 `dedup_hash` 为主键，`upsert` 是整行替换；删除是硬删 | `local_store.dart:229-233, 248-259, 324-340` |
| C11 | 入站帧到应答没有关联通道：ACK 只被记日志，不转发；`BROADCAST_PIN` / `BROADCAST_DELETE` 明确不处理 | `sync_session.dart:549-599` |
| C12 | 重连后的顺序：AUTH 成功 → 排空离线内容队列；没有收藏相关的钩子 | `sync_session.dart:525-546, 696-703` |
| C13 | 入站落地有 `hasLanded` 守卫（已落地的记录不重复落地），落地行 `pinned` 恒为 `false` | `services/broadcast_handler.dart:185-196, 237-252`；`services/mobile_broadcast_service.dart:497-550` |
| C14 | `AssistantFilter` 只有 全部 / 文本 / 图片 / 文件 | `features/assistant/assistant_state.dart:19-31` |
| C15 | 11 个文案键仍是「置顶」：`sectionPinned`、`itemPinAction`、`itemUnpinAction`、`emptyPinnedTitle`、`emptyPinnedBody`、`historyPinTooltip`、`historyUnpinTooltip`、`fileListPinnedSection`、`fileListButtonPin`、`fileListButtonUnpin`、`a11yItemPinnedState` | `apps/qcopy_app/lib/l10n/app_zh.arb:710-1156` |
| C16 | 本地库的可选能力用独立接口表达，由调用方做能力探测（`store is QueueSnapshotStore` / `RecentLookupStore`），现有测试替身不受影响 | `local_store.dart:162-190`；`sync_session.dart:106-107` |
| C17 | 删除是「本地立即硬删 + 应发时只发一次」：三个 notifier 各有一份删除路径，聊天页有 3 秒撤销窗口（窗口结束才发 `DELETE`），文件页与 ⌘K 立即发；离线即得到 `channelFailed`，**没有队列** | `features/assistant/assistant_providers.dart:439-484`；`features/files/file_list_providers.dart:666-680`；`features/history/popup/history_popup_providers.dart:266-280`；`domain/usecases/pin_item.dart:139-171` |
| C18 | `BroadcastChangePayload` 本来就按 `{record_id, server_ts, by_device}` 解析 `BROADCAST_PIN` 与 `BROADCAST_DELETE`；本地库对 `recent_items` 没有过期或清理，行只会在用户删除时消失；游标表 `cursor` 只有一行（id = 0） | `data/models/messages/control_payloads.dart:39-65`；`local_store.dart:204-211, 242-247` |

## 3. 架构设计

### 3.1 分层与模块

仓库的实际分层与角色规约的对应：**domain** = 内核的实体与持久化抽象 + 应用的 `domain/usecases`；**data** = 内核的传输、编解码与本地库实现；**presentation** = 应用的 `features/*` 与 `presentation/shared`。依赖方向：presentation → domain ← data。

| 模块 | 位置 | 职责（一句话） | 任务 |
| --- | --- | --- | --- |
| 协议适配 | 内核 `data/transport/lan_wire_codec.dart`、`data/models/messages/` | 线上帧与契约模型之间的形状转换 | T-5、T-7 |
| 推送用例 | 内核 `domain/usecases/push_clip.dart` | 发送一次推送并认领它的应答 | T-6 |
| 本地库 | 内核 `data/datasources/local_store.dart` | 持久化条目与收藏同步状态 | T-8 |
| 收藏用例 | 应用 `domain/usecases/toggle_favorite.dart` | 本地优先地切换收藏 | T-9 |
| 待发队列同步 | 应用 `services/outbox_sync.dart` | 补发待发的删除与收藏、对账 | T-10、T-11 |
| 远端变更处理 | 应用 `services/remote_change_handler.dart` | 把他机的收藏变更与删除落到本地 | T-12 |
| 删除用例 | 应用 `domain/usecases/remove_item.dart` | 本地优先地删除与撤销 | T-13 |
| 界面状态 | 应用三个 notifier | 让各界面看到同一份收藏状态 | T-14、T-16 |
| 收藏标记 | 应用 `presentation/shared/widgets/qcopy_favorite_mark.dart` | 一个词、一个图标、一种颜色 | T-15 |
| 壳层 | 应用 `core/router`、`core/shell`、`features/files` | 「已收藏」顶层项与收藏页 | T-17 |

### 3.2 领域模型与本地库（内核）

每行多一个**收藏同步状态**，它同时就是待发队列：

```dart
/// pin_sync 列的取值。
enum PinSync {
  /// 未收藏，或与中枢无差异。
  none,
  /// 本地状态尚未被中枢确认——待发。
  pending,
  /// 中枢已确认。
  synced,
  /// 中枢上没有这条记录（NOT_FOUND），收藏只存在于本机。
  localOnly,
}

class RecentItem {
  // 既有字段不变……
  final bool pinned;        // 期望的本地状态
  final PinSync pinSync;    // 默认 PinSync.none
}

/// LocalStore 的可选能力（沿用 QueueSnapshotStore / RecentLookupStore 的做法，C16）。
abstract class FavoriteStore {
  /// pin_sync = pending 的行，server_ts 升序——即待发队列。
  Future<List<RecentItem>> getPendingFavorites();
  /// 本地所有已收藏行的键，不设上限。
  Future<List<String>> getPinnedKeys();
  /// 按主键取一行。
  Future<RecentItem?> getRecent(String dedupHash);
  /// 按主键批量取行；分片由实现负责。
  Future<List<RecentItem>> getRecentByKeys(Iterable<String> keys);
  /// 写一行的收藏同步状态；行不存在时无操作。
  Future<void> setPinSync(String dedupHash, PinSync state);
  /// 「全部收藏（≤ favoriteLimit）+ 最近未收藏（≤ unpinnedLimit）」。
  Future<List<RecentItem>> getRecentWithFavorites({required int unpinnedLimit, int favoriteLimit = kFavoriteLoadLimit});
}

const int kFavoriteLoadLimit = 1000;
```

schema v2 → v3：

```sql
ALTER TABLE recent_items ADD COLUMN pin_sync TEXT NOT NULL DEFAULT 'none';
CREATE INDEX IF NOT EXISTS idx_recent_pinned ON recent_items (pinned, server_ts DESC);
```

`getRecentWithFavorites` 是两段查询（`pinned = 1` 取前 `favoriteLimit`、`pinned = 0` 取前 `unpinnedLimit`）合并后按 `server_ts DESC` 排序，取代三个界面现在的 `getRecent(200)`。存量行的 `pin_sync` 取默认值 `none`——即「未收藏或无需同步」，不回填（PRD §4 数据迁移）。

**状态迁移**（`pinned`，`pinSync`）：

| 当前 | 事件 | 之后 |
| --- | --- | --- |
| `false, none` | 用户收藏 | `true, pending` |
| `true, pending` 或 `true, synced` | 用户取消收藏 | `false, pending` |
| `true, localOnly` | 用户取消收藏 | `false, none`（中枢本来就没有） |
| `false, pending` | 用户再次收藏 | `true, pending`（合并，只留最新） |
| `true/false, pending` | 中枢 `accepted: true` | `true, synced` / `false, none` |
| `true, pending` | 中枢 `NOT_FOUND` 或 `ERROR` | `true, localOnly` |
| `false, pending` | 中枢 `NOT_FOUND` 或 `ERROR` | `false, none` |
| 任意非 `pending` | 他机 `BROADCAST_PIN{pinned: p}` | `p, synced` |
| `false, none` | 入站 `BROADCAST_CLIP{pinned: true}` 首次落地 | `true, synced` |

本地删除一行即硬删（现状），待发状态随行消失，不会留下孤立的待发收藏（E11）。

**删除的待发队列**（PRD P0-8，2026-12-04 决定）。本地行是硬删的，待发删除不能挂在行上，单独一张表；它与行的增删在**同一事务**里完成——E10 的顺序原则对删除同样成立：

```dart
/// LocalStore 的可选能力：待发删除与对账用的删除游标。
abstract class DeleteOutboxStore {
  /// 同一事务：硬删该行并把它记入待发删除。
  Future<void> deleteAndEnqueue(String dedupHash);
  /// 同一事务：撤销——还原该行并移出待发删除。
  Future<void> restoreAndDequeue(RecentItem item);
  /// 他机的删除或对账结果：本地有这一行就硬删；待发删除里有的话一并移出。返回是否真的删了一行。
  Future<bool> removeRemote(String dedupHash);
  /// 待发删除的键，入队时间升序。
  Future<List<String>> getPendingDeletes();
  /// 对账用的删除游标。
  Future<int> getDeletedCursor();
  Future<void> setDeletedCursor(int value);
}
```

schema v3 里再加一张表、给游标表加一列：

```sql
CREATE TABLE IF NOT EXISTS pending_deletes (
  dedup_hash TEXT PRIMARY KEY NOT NULL,
  queued_at  INTEGER NOT NULL
);
ALTER TABLE cursor ADD COLUMN deleted_cursor INTEGER NOT NULL DEFAULT 0;
```

收藏与删除不会同时待发：删除把行硬删，行上的 `pin_sync = pending` 随之消失（E11）。

### 3.3 内核协议改动

| 文件 | 改动 |
| --- | --- |
| `lan_wire_codec.dart` | `flattenPushClipPayload` 输出 `dedup_hash`；`_broadcastFromRecord` 透传 `pinned` |
| `push_clip_payload.dart` | 不变（字段早已存在，C1） |
| `broadcast_clip_payload.dart` | 新增 `pinned`（`bool`，默认 `false`） |
| `control_payloads.dart` | `BroadcastChangePayload` 新增可选 `pinned`（`BROADCAST_PIN` 用）；`BROADCAST_DELETE` 的 `{record_id, server_ts, by_device}` 早已能解析，不改 |
| `ack_payload.dart` | 新增可选 `recordId`（`record_id`）与 `reason` |
| `message_type.dart`、`favorites_payloads.dart` | 新增 `favoritesQuery`（`FAVORITES_QUERY`）与 `favoritesSnapshot`（`FAVORITES_SNAPSHOT`）及两个 payload 类（查询带可选的 `deletedSince`，快照带 `deleted` 与 `deletedCursor`）；`.g.dart` 用 build_runner 生成 |
| `message_envelope.dart` | payload 工厂的 `switch` 增加两个 case（`JsonMessageCodec` 是通用的，不改） |
| `domain/usecases/push_clip.dart` | 只认领 `ts` 等于本次请求 `ts` 的 ACK / ERROR（契约 §1） |

`ts` 关联同时消除了 C5 的隐患：收藏真正开始工作后，一次收藏的 ACK 不再会被正在等应答的推送吃掉、把游标重置为 0。

### 3.4 应用服务

**`ToggleFavorite`（T-9）**——取代 `PinItem` 的「先发中枢」：

```dart
class ToggleFavorite {
  ToggleFavorite({required LocalStore localStore, required ClipLedger ledger});
  /// 本地即生效：一次单行写入同时落下期望状态与 pending，再通知账本。本地没有这一行时返回 null。
  Future<RecentItem?> toggle(RecentItem item);
}
```

一次 `upsert` 就是「先持久化待发变更、再改本地标志」（E10）：两者在同一行里，要么都在、要么都不在。`PinItem` 及其 `PinOutcome` / `PinItemResult` 删除；`PinChannel` / `SessionPinChannel` 保留给删除用。

**`ClipLedger`** 增加两条变更流：`Stream<RecentItem> get favorites`（某行的收藏状态变了，发出变化后的整行）与 `Stream<String> get removals`（某行被删除——本机删的、他机删的、对账删的都算）。账本仍是「这台设备上发生了什么」的唯一漏斗（C8）。

**`RemoveItem`（T-13）**——本地优先的删除，取代三个 notifier 里各自的「硬删 + 只发一次」（C17）：

```dart
class RemoveItem {
  RemoveItem({required LocalStore localStore, required ClipLedger ledger});
  /// 本机删除：同一事务硬删该行并记入待发删除，再通知账本。
  Future<void> deleteLocally(RecentItem item);
  /// 撤销窗口内撤销：同一事务还原该行并移出待发删除。
  Future<void> undo(RecentItem item);
  /// 他机的删除（实时广播或对账）：本地有就删并通知账本，没有就什么都不做。
  Future<bool> applyRemote(String dedupHash);
}
```

聊天页的撤销窗口不变：`deleteItem` 仍先本地删除并暂存，窗口结束后不再「发一次 `DELETE`」，而是触发 `outboxSync.flush()`；撤销则调 `RemoveItem.undo`。文件页与 ⌘K 没有撤销窗口，删除后立即触发一次补发。`DeleteItem`（只负责发 `DELETE` 帧）保留，由补发调用。

**`OutboxSync`（T-10 / T-11）**：补发与对账，收藏和删除共用一条串行通道。

```dart
/// 对会话的 DIP 缝：测试注入录制替身。
abstract class ControlTransport {
  bool get isOnline;
  Future<MessageEnvelope?> request(MessageEnvelope envelope, {required Duration timeout});
}

class OutboxSync {
  OutboxSync({required LocalStore localStore, required ClipLedger ledger,
      required ControlTransport transport, required String deviceId,
      Duration ackTimeout = const Duration(seconds: 5)});
  Future<OutboxFlushReport> flush();       // 补发：先删除后收藏
  Future<OutboxReconcileReport> reconcile();
  Future<void> onOnline();                 // flush → reconcile
}
```

*补发 `flush`*：先取待发删除（入队升序），逐条串行发 `DELETE{record_id: 键}`；再取 `pin_sync = pending` 的行（升序），逐条发 `PIN{record_id: 键, pinned: 行.pinned}`。每条都等应答：

- 收不到应答（超时 / 离线）→ 停止本轮，保持待发，下次重连再发。
- 应答回显的 `record_id` 存在且不等于该键 → 丢弃，继续等。
- `accepted: true` → 收藏标 `synced`（未收藏行回 `none`）；删除移出待发队列。
- 删除收到 `NOT_FOUND` → 移出待发队列（中枢上本来就没有，删除照常成立，E7）。收藏收到 `NOT_FOUND` 或任何 `ERROR` → `localOnly`（未收藏行 → `none`）；删除收到其他 `ERROR` → 保留待发并记日志。
- **等待应答期间用户又操作了一次**：处理结果前重读——收藏行已不是 `pending`、或该键已不在待发删除里，本次结果作废（E5）。

*对账 `reconcile`*：`FAVORITES_QUERY{keys: 本地全部已收藏的键, deleted_since: 删除游标}` → `FAVORITES_SNAPSHOT`，按契约 §5 第 8 条逐行应用收藏；再把快照里 `deleted` 的每个键交给 `RemoveItem.applyRemote`，最后保存 `deleted_cursor`。应答是 `ERROR`（含旧中枢的 `unknown type`）或超时 → 跳过并记日志（AC-18）。

*触发时机*：`MobileSyncSession` 新增一个可选回调 `onBacklogDrained`，在 `_onAuthenticated` 的 `_drainQueue()` 之后调用；DI 把它接到 `OutboxSync.onOnline()`。于是顺序固定为「先补传离线期间的内容 → 再补发删除与收藏 → 最后对账」（AC-10、E9、E22），且只在重连成功后与启动时已在线触发（AS-11）。

*会话 API*：`MobileSyncSession.requestControl(envelope, timeout)` 发一条控制帧并返回中枢对它的应答（`ts` 相同的第一条 ACK 或非致命 ERROR），超时或离线返回 `null`。实现上在 `_onInbound` 里把 ACK 与非致命 ERROR 同时送进一个内部的应答流；既有的日志与转发行为不变。

**`RemoteChangeHandler`（T-12）**：订阅 `session.incoming`。

- `BROADCAST_PIN`：`by_device` 是自己 → 忽略；本地有该键且非 `pending` → 应用 `pinned` 并标 `synced`；本地没有 → 忽略。
- `BROADCAST_DELETE`：`by_device` 是自己 → 忽略；否则 `RemoveItem.applyRemote(键)`，不提供撤销。

两个落地管线（桌面 `broadcast_handler.dart`、移动 `mobile_broadcast_service.dart`）构造 `RecentItem` 时带上 `payload.pinned`，并在落地后撤回同键的待发删除（E22）。### 3.5 状态管理（Riverpod）

- 新增 provider：`toggleFavoriteProvider`、`removeItemProvider`、`outboxSyncProvider`、`controlTransportProvider`、`remoteChangeHandlerProvider`（在 `core/di/sync_providers.dart` 与 `core/di/broadcast_providers.dart`）。
- 三个 notifier（聊天、文件、⌘K 历史）的 `build()` 改用 `getRecentWithFavorites`（store 具备 `FavoriteStore` 能力时；否则退回 `getRecent`，测试替身无需改动），并额外订阅 `ledger.favorites` 与 `ledger.removals`：收藏变更 → 就地替换或插入该行；删除 → 移除。
- `togglePin` 改为「`ToggleFavorite.toggle` → 更新自己的 state → `unawaited(outboxSync.flush())`」。方法名保持不变，页面调用点不动。
- 三个 notifier 的删除路径统一改为 `RemoveItem.deleteLocally`；聊天页的撤销窗口结束时触发补发而不是自己发帧，撤销调 `RemoveItem.undo`；文件页与 ⌘K 删除后立即触发一次补发。`deleteItem` / `undoDelete` 的方法名与页面调用点不变。
- 收藏页与文件页共用 `FileListPage`（已实现）：可见范围是路由的属性，不写回共享状态（PRD AS-16）。

### 3.6 UI 收敛

`QCopyFavoriteMark`（UI 设计 §7 的建议）：参数「是否已收藏」「是否仅本机」「尺寸档位」「点击回调」，内部包含星标、角标与 Tooltip。替换 5 处图标点（`qcopy_context_menu.dart:154`、`qcopy_item_row.dart:904 / 1009 / 1013`、`summary_card.dart:130`）与 3 处着色点（`qcopy_item_row.dart` 行内按钮、`file_preview_pane.dart:284`、`summary_card.dart:130`）。「仅本机」的输入是 `item.pinSync == PinSync.localOnly`。

文案按 UI 设计 §7 的清单改 11 个键、新增 `filterFavorite` 与 `favoriteLocalOnlyTooltip`（`shellTabFavorites` 已有），跑 `flutter gen-l10n`。

### 3.7 日志（P1-3）

统一前缀 `fav.`，只记键与状态，不出现内容正文：

| 站点 | 内容 |
| --- | --- |
| `fav.local` | 本地生效：键、`pinned`、`sync=pending` |
| `fav.flush` | 每条补发的结果：键、应答 `accepted` / `code`、之后的状态；本轮汇总 |
| `fav.reconcile` | 快照规模（`pinned` / `missing` / 请求数）、应用的变更数；被跳过时的原因 |
| `fav.broadcast` | 收到他机的 `BROADCAST_PIN`：键、`pinned`、`by_device` 是否为自己 |

### 3.8 错误处理

收藏链路上**没有面向用户的错误**：所有失败都表现为「本地状态照常、留待下次重连」，并写一行日志。

| 情况 | 处理 |
| --- | --- |
| 离线 / 未配对点收藏或删除 | 收藏：本地立即生效并标 `pending`（P0-2）；删除：本地行与待发删除在同一事务落库（P0-8） |
| 补发超时、连接中断、设备被吊销 | 保持 `pending`；重新配对后继续补发（E2、E6） |
| 中枢 `NOT_FOUND` | 收藏：`localOnly`，星标加角标，对账时不清除（E7）；删除：移出待发队列 |
| 中枢回未知类型错误 / 网络失败 | 跳过本次对账并记日志（AC-18、E15） |
| 他机删除了本机正待发收藏的内容 | 本地行删除，待发收藏随行消失；已发出的 PIN 的结果作废 |
| 本地库不具备 `FavoriteStore` 能力 | 界面退回原加载规则；收藏仍可用但不补发（仅测试替身会出现） |

## 4. 架构图

### 4.1 组件图

```plantuml
@startuml
title 收藏 · 客户端组件（Presentation → Domain ← Data）
skinparam packageStyle rectangle
package "presentation (apps/qcopy_app)" {
  [AssistantNotifier / FileListNotifier\nHistoryPopupNotifier] as VM
  [QCopyFavoriteMark] as Mark
  [AssistantPage / FileListPage / SummaryPanel] as Pages
}
package "domain" {
  [ToggleFavorite\n( apps/lib/domain/usecases )] as UseCase
  [RemoveItem\n( apps/lib/domain/usecases )] as Remove
  [RecentItem / PinSync\n( kernel/data/datasources )] as Model
  [LocalStore + FavoriteStore + DeleteOutboxStore\n( trait )] as Store
  [ClipLedger\n( apps/lib/services )] as Ledger
}
package "data (packages/qcopy_sync)" {
  [SqfliteLocalStore\nschema v3] as Sqflite
  [LanWireCodec + 消息模型] as Codec
  [PushClipUseCase] as Push
  [MobileSyncSession\nrequestControl / onBacklogDrained] as Session
  [OutboxSync\nflush / reconcile] as Sync
  [RemoteChangeHandler] as Bcast
}
Pages --> VM
Pages --> Mark
VM --> UseCase
VM --> Remove
VM --> Ledger
VM --> Store
UseCase --> Store
UseCase --> Ledger
Remove --> Store
Remove --> Ledger
Sync --> Store
Sync --> Ledger
Sync --> Remove
Bcast --> Store
Bcast --> Ledger
Bcast --> Remove
Sync --> Session
Bcast --> Session
Push --> Codec
Session --> Codec
Store <|.. Sqflite
Model <.. Sqflite
@enduml
```

### 4.2 时序图

```plantuml
@startuml
title 收藏 · 客户端时序（收藏与删除对称）
participant "用户" as U
participant "Notifier（任一界面）" as N
participant "ToggleFavorite / RemoveItem" as T
participant "LocalStore\n(pin_sync / pending_deletes)" as S
participant "ClipLedger" as L
participant "OutboxSync" as F
participant "MobileSyncSession" as M
participant "中枢" as H
participant "其他界面" as O

== 离线点收藏 ==
U -> N : 点星标
N -> T : toggle(item)
T -> S : upsert(pinned: true, pinSync: pending)   // 一次单行写入
S --> T : updated
T -> L : favoriteChanged(updated)
L -->> N : favorites
L -->> O : favorites                            // 下一帧一致
N -> F : flush()  (unawaited)
F -> F : 离线，无事可做，保持 pending

== 离线删除（撤销窗口结束）==
U -> N : 删除
N -> T : deleteLocally(item)
T -> S : 同一事务：硬删该行 + 记入待发删除
T -> L : removed(key)
L -->> N : removals
L -->> O : removals
… 3 秒撤销窗口结束，没有被撤销 …
N -> F : flush()  (unawaited)
F -> F : 离线，删除留在待发队列

== 重连：先补传内容、再补发删除与收藏、最后对账 ==
M -> M : AUTH 成功
M -> M : 排空离线内容队列
M -> F : onBacklogDrained → onOnline()
F -> S : getPendingDeletes()
F -> M : requestControl(DELETE{record_id: K})
M -> H : DELETE
H --> M : ACK{accepted: true, record_id: K}  (ts 回显)
M --> F : 应答
F -> S : 移出待发删除
F -> S : getPendingFavorites()
F -> M : requestControl(PIN{record_id: K2, pinned: true})
M -> H : PIN
H --> M : ACK{accepted: true, record_id: K2}  (ts 回显)
M --> F : 应答
F -> S : setPinSync(K2, synced)
F -> L : favoriteChanged
F -> M : requestControl(FAVORITES_QUERY{keys, deleted_since})
M -> H : FAVORITES_QUERY
H --> M : FAVORITES_SNAPSHOT{pinned, missing, deleted, deleted_cursor}
M --> F : 快照
F -> S : 按契约 §5.8 逐行应用收藏（pending 行不动）
F -> T : applyRemote(deleted 里的每个键)
F -> S : setDeletedCursor(deleted_cursor)
F -> L : favoriteChanged × n / removed × m

== 在线：他机收藏或删除了我也持有的内容 ==
H -> M : BROADCAST_PIN{record_id: K, pinned: true, by_device: B}
M -> F : incoming
F -> S : getRecent(K) → 非 pending
F -> S : upsert(pinned: true, pinSync: synced)
F -> L : favoriteChanged
L -->> N : favorites
L -->> O : favorites
H -> M : BROADCAST_DELETE{record_id: K, by_device: B}
M -> F : incoming
F -> T : applyRemote(K)
T -> S : 本地有这一行 → 硬删；待发删除里有的话一并移出
T -> L : removed(K)
L -->> N : removals
L -->> O : removals
@enduml
```

### 4.3 部署图

```plantuml
@startuml
title 收藏 · 部署
node "设备 A（桌面）" as A {
  component "QCopy 客户端" as A1
  database "qcopy_sync.db\nschema v3" as A2
}
node "设备 B（手机）" as B {
  component "QCopy 客户端" as B1
  database "qcopy_sync.db\nschema v3" as B2
}
node "中枢（fnOS / NAS）" as H {
  component "LAN 网关 :9443" as G
  database "clipboard_records" as DB
}
A1 --> A2
B1 --> B2
A1 --> G : PUSH_CLIP / PIN / DELETE / FAVORITES_QUERY\nACK / BROADCAST_CLIP / BROADCAST_PIN / FAVORITES_SNAPSHOT
B1 --> G : 同上
G --> DB
@enduml
```

## 5. 任务拆分

编号承接中枢方案：内核 T-5 至 T-8，应用 T-9 至 T-18。标 `cross_stack: true` 的任务依赖协议契约（随本方案发布），不要求中枢先合并；其自动化测试用中枢的测试替身，真机验收等用户发版（PRD §9）。

`stack` 一律填 `flutter`——它是编排器路由工程师的键，只认 `flutter` / `rust` / `vue`。内核与应用的区别写在 `package` 上：内核任务在 `packages/qcopy_sync`，用 `dart test`；应用任务在 `apps/qcopy_app`，用 `flutter test`。

每条 `acceptance_checklist` 的 `criterion` 是 PRD 原文（逐字，含粗体标记），括号里注明本任务负责的那一侧；同一句原文出现在几个任务里，就由那几个任务各验自己的一侧。

### T-5 线上编解码

- `task_name`: 收藏
- `module`: `packages/qcopy_sync/lib/data/transport/lan_wire_codec.dart + packages/qcopy_sync/lib/data/models/messages/{broadcast_clip_payload,control_payloads,ack_payload}.dart`
- `stack`: flutter
- `package`: `packages/qcopy_sync`（内核，`dart test`）
- `responsibility`: 线上帧带上内容键、保留收藏状态、解析应答标识
- `interfaces`:
  - `BroadcastClipPayload.pinned` — `bool`，默认 `false`
  - `BroadcastChangePayload.pinned` — `bool?`
  - `AckPayload.recordId` / `AckPayload.reason` — `String?`
- `dependencies`: 无；`cross_stack: true`（契约 §4.1、§4.4 至 §4.6）
- `data_models`: `AckPayload{recordId?, reason?}`；`BroadcastClipPayload{pinned}`；`BroadcastChangePayload{pinned?}`
- `protocol_affected`: `PUSH_CLIP`、`BROADCAST_CLIP`、`BROADCAST_PIN`、`BROADCAST_DELETE`、`ACK`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T5-1` — 推送帧出站保留 `dedup_hash`（AC-1、AC-2 的客户端前提：中枢按它解析收藏）
    - source: PRD §3 P0-1；§6 范围「推送帧转发自己的内容键」
    - verification: `dart test test/data/transport/lan_wire_codec_test.dart`（新增 `push_clip_forwards_dedup_hash`、`push_clip_without_dedup_hash_still_encodes`）
    - status: pending
  - `AC-T5-2` — **Given** 设备 A 收到过设备 B 推送的一条文件；**When** A 对该条目点「收藏」；**Then** 中枢对应记录为已收藏（**客户端前提**：入站帧的 `dedup_hash` 原样透传，接收方与来源方键相同）
    - source: PRD §5 AC-2
    - verification: `dart test test/data/transport/lan_wire_codec_test.dart`（新增 `broadcast_clip_keeps_dedup_hash`）
    - status: pending
  - `AC-T5-3` — 新内容落地时中枢标记为已收藏：该条目在本设备首次落地即显示为已收藏，并进入「已收藏」分组（**内核部分**：入站帧保留 `pinned`）
    - source: PRD §8 E16
    - verification: `dart test test/data/transport/lan_wire_codec_test.dart`（新增 `broadcast_clip_keeps_pinned`）；`dart test test/contract/codec_roundtrip_test.dart`
    - status: pending
  - `AC-T5-4` — ACK 丢失或乱序：客户端按 ACK 里回显的 `record_id` 关联结果，不依赖到达顺序；没等到 ACK 的条目留在队列，下次重发（**内核部分**：`AckPayload` 能解析回显的 `record_id` 与 `reason`，见 PRD AS-10；应答的认领在 AC-T10-8）
    - source: PRD §9 AS-10；§8 E3
    - verification: `dart test test/contract/codec_roundtrip_test.dart`（新增 `ack_payload_parses_record_id_and_reason`）
    - status: pending
  - `AC-T5-5` — **Given** A、B 都在线且都持有同一条内容，B 上已收藏；**When** A 删除它且撤销窗口结束；**Then** B 不做任何操作即不再显示该内容，收藏也随之消失（**内核前提**：`BROADCAST_DELETE` 的 `{record_id, server_ts, by_device}` 可解析——模型早已具备，只补测试）
    - source: PRD §5 AC-23
    - verification: `dart test test/contract/codec_roundtrip_test.dart`（新增 `broadcast_delete_roundtrip`）
    - status: pending
- `principle_check`: SRP：只做形状转换｜OCP：新增可选字段，既有调用方不改｜精准修改：四个文件

### T-6 推送用例的应答归属

- `task_name`: 收藏
- `module`: `packages/qcopy_sync/lib/domain/usecases/push_clip.dart`
- `stack`: flutter
- `package`: `packages/qcopy_sync`（内核，`dart test`）
- `responsibility`: 推送只认领与自己请求 `ts` 相同的应答
- `interfaces`: （无新增；改的是 `PushClipUseCase` 内部的应答认领）
- `dependencies`: 无；`cross_stack: true`（契约 §1 应答关联）
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T6-1` — ACK 丢失或乱序：客户端按 ACK 里回显的 `record_id` 关联结果，不依赖到达顺序；没等到 ACK 的条目留在队列，下次重发（**推送用例部分**：`PUSH_CLIP` 的 ACK 里 `record_id` 是中枢新建的 UUID，客户端事先无从得知，所以推送按回显的请求 `ts` 关联；按 `record_id` 关联的是收藏 / 删除的应答，见 AC-T10-8）
    - source: PRD §8 E3；契约 §1
    - verification: `dart test test/domain/usecases/push_clip_test.dart`（新增 `push_ignores_an_ack_that_answers_another_request`：先到达一条 `ts` 不同的 ACK，断言既不被当作成功、也不调用 `advanceCursor`；随后的正确应答才被认领）
    - status: pending
- `principle_check`: SRP：只改应答认领｜LSP：替身传输不变｜简洁优先：一个判定条件

### T-7 对账帧模型

- `task_name`: 收藏
- `module`: `packages/qcopy_sync/lib/data/models/messages/favorites_payloads.dart + packages/qcopy_sync/lib/data/models/messages/favorites_payloads.g.dart + packages/qcopy_sync/lib/data/models/messages/message_type.dart + packages/qcopy_sync/lib/data/models/messages/message_envelope.dart`
- `stack`: flutter
- `package`: `packages/qcopy_sync`（内核，`dart test`）
- `responsibility`: `FAVORITES_QUERY` 与 `FAVORITES_SNAPSHOT` 的模型与编解码
- `interfaces`:
  - `FavoritesQueryPayload` — `List<String> keys`、`int? deletedSince`
  - `FavoritesSnapshotPayload` — `List<String> pinned`、`List<String> missing`、`List<DeletedKeyPayload> deleted`、`int deletedCursor`
  - `DeletedKeyPayload` — `String recordId`、`int deletedAt`
  - `MessageType.favoritesQuery`（`FAVORITES_QUERY`）、`MessageType.favoritesSnapshot`（`FAVORITES_SNAPSHOT`）
- `dependencies`: T-5（同在 `codec_roundtrip_test.dart` 里追加用例，串行以免合并冲突）；`cross_stack: true`（契约 §4.7、§4.8）
- `data_models`: `FavoritesQueryPayload{keys, deletedSince?}`；`FavoritesSnapshotPayload{pinned, missing, deleted, deletedCursor}`；`DeletedKeyPayload{recordId, deletedAt}`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T7-1` — 对账帧可编解码往返（AC-8、AC-9、AC-25 的模型前提）
    - source: PRD §3 P0-3；契约 §4.7、§4.8
    - verification: `dart test test/contract/codec_roundtrip_test.dart`（新增两帧的往返，快照含 `deleted` 与 `deleted_cursor`）；`dart test test/codec/message_type_test.dart`（类型数 20 → 22）
    - status: pending
- `principle_check`: SRP：只加模型｜OCP：分发增加两个分支，不改既有｜DIP：纯 Dart，零宿主依赖

### T-8 本地库 v3

- `task_name`: 收藏
- `module`: `packages/qcopy_sync/lib/data/datasources/local_store.dart`
- `stack`: flutter
- `package`: `packages/qcopy_sync`（内核，`dart test`）
- `responsibility`: 持久化收藏同步状态与待发删除，并提供「全部收藏 + 最近未收藏」与按键查询
- `interfaces`:
  - `PinSync` — `none / pending / synced / localOnly`
  - `RecentItem.pinSync` — `PinSync`，默认 `none`
  - `FavoriteStore` — `getPendingFavorites()`、`getPinnedKeys()`、`getRecent(key)`、`getRecentByKeys(keys)`、`setPinSync(key, state)`、`getRecentWithFavorites({unpinnedLimit, favoriteLimit})`
  - `kFavoriteLoadLimit` — `1000`
  - `DeleteOutboxStore.deleteAndEnqueue` — `Future<void> Function(String dedupHash)`（同一事务：硬删该行并记入待发删除）
  - `DeleteOutboxStore.restoreAndDequeue` — `Future<void> Function(RecentItem item)`（同一事务：还原该行并移出待发删除）
  - `DeleteOutboxStore.removeRemote` — `Future<bool> Function(String dedupHash)`
  - `DeleteOutboxStore.getPendingDeletes` — `Future<List<String>> Function()`
  - `DeleteOutboxStore.getDeletedCursor` / `DeleteOutboxStore.setDeletedCursor` — `Future<int> Function()` / `Future<void> Function(int)`
- `dependencies`: 无
- `data_models`: `PinSync{none, pending, synced, localOnly}`；`RecentItem{pinSync}`；`recent_items` 新列 `pin_sync TEXT NOT NULL DEFAULT 'none'` 与索引 `idx_recent_pinned`；新表 `pending_deletes{dedup_hash, queued_at}`；`cursor` 新列 `deleted_cursor INTEGER NOT NULL DEFAULT 0`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T8-1` — **Given** 一条收藏之后又落地了 300 条新内容；**When** 打开任意界面；**Then** 该收藏仍然可见，且位于「已收藏」分组（**内核部分**）
    - source: PRD §5 AC-13
    - verification: `dart test test/data/datasources/local_store_test.dart`（新增 `getRecentWithFavorites_keeps_favorites_beyond_the_unpinned_window`）
    - status: pending
  - `AC-T8-2` — 收藏数量超过加载上限：界面只加载最近的 1000 条收藏，其余保留在本地库；中枢状态不受影响
    - source: PRD §8 E14；§4 性能
    - verification: `dart test test/data/datasources/local_store_test.dart`（新增 `getRecentWithFavorites_caps_favorites_and_keeps_the_rest_stored`）
    - status: pending
  - `AC-T8-3` — 各界面的加载规则改为「全部收藏 + 最近未收藏内容」（存储层提供该查询）
    - source: PRD §3 P0-5
    - verification: 同上两个用例 + `getRecentWithFavorites_returns_unpinned_newest_first`
    - status: pending
  - `AC-T8-4` — 收藏过程中应用被杀：先持久化待发变更、再改本地标志。重启并联网后，最终状态等于用户最后一次操作（**存储层**：`pinned` 与 `pin_sync` 同一行写入，重开数据库后仍在）
    - source: PRD §8 E10
    - verification: `dart test test/data/datasources/local_store_test.dart`（新增 `pinned_and_pending_survive_reopen`）
    - status: pending
  - `AC-T8-5` — v1 / v2 数据库升级到 v3：`pin_sync` 默认 `none`，既有行与游标不变
    - source: PRD §4 数据迁移（不回填）
    - verification: `dart test test/data/datasources/local_store_test.dart`（新增 `upgrade_from_v2_adds_pin_sync_defaulting_to_none`）
    - status: pending
  - `AC-T8-6` — 删除过程中应用被杀：撤销窗口内被杀：重启并联网后删除照常到达中枢，没有撤销就是删；最终状态等于用户最后一次操作（**存储层**：行删除与待发删除在同一事务写入，重开数据库后待发删除仍在；撤销把两者一起还原）
    - source: PRD §8 E24
    - verification: `dart test test/data/datasources/local_store_test.dart`（新增 `delete_and_enqueue_survive_reopen`、`restore_and_dequeue_reverts_both`）
    - status: pending
- `principle_check`: SRP：只管持久化｜ISP：能力接口只含收藏相关查询｜LSP：`FavoriteStore` 可被替身实现｜OCP：新接口不改 `LocalStore`

### T-9 本地优先的收藏用例与账本变更流

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/domain/usecases/toggle_favorite.dart + apps/qcopy_app/lib/services/clip_ledger.dart`（删除 `domain/usecases/pin_item.dart` 中的 `PinItem`）
- `stack`: flutter
- `responsibility`: 点击即本地生效并标记待发，再通知各界面
- `interfaces`:
  - `ToggleFavorite.toggle(RecentItem) → Future<RecentItem?>`
  - `ClipLedger.favorites` — `Stream<RecentItem>`；`ClipLedger.removals` — `Stream<String>`
- `dependencies`: T-8
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T9-1` — **Given** 设备离线或未配对；**When** 用户点「收藏」；**Then** 界面立即显示已收藏（星标、分组、侧栏计数同步变化），没有错误提示；杀掉应用重开后仍是已收藏（**用例层**：本地立即写入 `pinned + pending`，全程不碰网络；「重开仍在」的持久化见 AC-T8-4；界面上的星标、分组与计数见 AC-T14-5）
    - source: PRD §5 AC-5
    - verification: `flutter test test/domain/usecases/toggle_favorite_test.dart`（新增 `toggle_offline_applies_locally_and_marks_pending`，断言写入期间没有任何网络调用）
    - status: pending
  - `AC-T9-2` — 同一条目快速连点两次：以最后一次为准；待发队列按记录合并，只保留最新状态
    - source: PRD §8 E5
    - verification: 同上文件（新增 `double_toggle_keeps_only_the_latest_state`）
    - status: pending
  - `AC-T9-3` — 删除一条已收藏的内容：本地删除后收藏随之消失，侧栏计数减 1，不留下孤立的待发收藏（**用例与账本部分**：硬删该行，`pin_sync = pending` 随行消失；界面上的计数见 AC-T13-3）
    - source: PRD §8 E11
    - verification: 同上文件（新增 `deleting_a_pending_favorite_leaves_nothing_to_send`，与 T-13 共用）
    - status: pending
  - `AC-T9-4` — 每条收藏的本地生效写一行 pipeline 日志，日志里不出现内容正文
    - source: PRD §3 P1-3；§4 可观测性
    - verification: 同上文件（新增 `logs_local_apply_without_content`）
    - status: pending
- `principle_check`: SRP：只负责状态迁移｜DIP：依赖 `LocalStore` 与账本抽象｜简洁优先：删掉「先发中枢」的旧用例

### T-10 补发（删除与收藏）与应答关联

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/services/outbox_sync.dart（flush）+ apps/qcopy_app/lib/services/sync_session.dart + apps/qcopy_app/lib/core/di/sync_providers.dart`
- `stack`: flutter
- `responsibility`: 联网后把待发的删除与收藏按序补发到中枢，并按回显的键记录结果
- `interfaces`:
  - `OutboxSync.flush() → Future<OutboxFlushReport>`；`OutboxSync.onOnline()`
  - `ControlTransport.isOnline`、`ControlTransport.request(envelope, timeout) → Future<MessageEnvelope?>`
  - `MobileSyncSession.requestControl(envelope, timeout) → Future<MessageEnvelope?>`
  - `MobileSyncSession.onBacklogDrained` — `Future<void> Function()?`
- `dependencies`: T-9、T-5、T-6；`cross_stack: true`（契约 §4.2、§4.3、§4.4、§5）
- `protocol_affected`: `PIN`、`DELETE`、`ACK`、`ERROR`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T10-1` — **Given** 设备离线期间收藏了 2 条、取消了 1 条；**When** 设备重连；**Then** 中枢上这 3 条记录的状态与本地一致；随后的对账不改变本地状态
    - source: PRD §5 AC-6
    - verification: `flutter test test/services/outbox_sync_test.dart`（新增 `flush_delivers_every_pending_change_and_marks_synced`，中枢替身记录收到的 PIN）
    - status: pending
  - `AC-T10-2` — **Given** 设备 A 已配对在线，历史里有它自己复制的一条文本；**When** 用户在聊天页对该条目点「收藏」；**Then** 中枢对应记录为已收藏，ACK 为 `accepted: true`（**客户端侧**：帧里的 `record_id` 就是该条目的本地键）
    - source: PRD §5 AC-1
    - verification: 同上文件（新增 `flush_sends_pin_with_the_item_key`）
    - status: pending
  - `AC-T10-3` — **Given** 中枢上已没有该记录（已过期、已删除，或属于修复前的存量数据）；**When** 用户收藏它；**Then** 中枢回 `NOT_FOUND`；本地显示为已收藏并带「仅本机收藏」提示；重启应用后仍是已收藏（**客户端侧**：补发收到 `NOT_FOUND` 后标 `localOnly`，重开数据库后仍是已收藏；角标本身见 AC-T15-3）
    - source: PRD §5 AC-4
    - verification: 同上文件（新增 `not_found_keeps_the_favorite_as_local_only`，含重开数据库后的断言）
    - status: pending
  - `AC-T10-4` — 发送中途断开：变更已在本地生效并留在待发队列；下次重连重发。重复发送同一状态对中枢无副作用
    - source: PRD §8 E2
    - verification: 同上文件（新增 `flush_stops_on_timeout_and_leaves_the_rest_pending`、`flush_is_idempotent`）
    - status: pending
  - `AC-T10-5` — 设备被吊销：无法补发；本地收藏与待发队列都保留，重新配对后继续补发
    - source: PRD §8 E6
    - verification: 同上文件（新增 `revoked_device_keeps_pending_until_repaired`）
    - status: pending
  - `AC-T10-6` — 未配对期间收藏了尚未上传的内容：配对后先补传内容、再补发收藏；中枢记录为已收藏；本地键保持不变（**客户端侧**：内容队列先排空、收藏后补发，本地键全程不改；「中枢记录为已收藏」是 AC-T2-1 那条路径在中枢侧验证）
    - source: PRD §8 E9
    - verification: `flutter test test/services/sync_session_test.dart`（新增 `on_authenticated_drains_clips_before_favorites`：记录「内容队列排空」与「收藏同步开始」的先后）
    - status: pending
  - `AC-T10-7` — 每条收藏的入队、补发结果写一行 pipeline 日志
    - source: PRD §3 P1-3
    - verification: `flutter test test/services/outbox_sync_test.dart`（新增 `logs_each_flush_result_without_content`）
    - status: pending
  - `AC-T10-8` — ACK 丢失或乱序：客户端按 ACK 里回显的 `record_id` 关联结果，不依赖到达顺序；没等到 ACK 的条目留在队列，下次重发
    - source: PRD §8 E3；§9 AS-10
    - verification: `flutter test test/services/outbox_sync_test.dart`（新增 `flush_ignores_an_ack_that_echoes_another_key`：先到达一条 `record_id` 不是当前键的 ACK，断言当前条目的状态不变、也不记为成功；随后的正确应答才被认领）；「没等到 ACK」的部分与 AC-T10-4 共用 `flush_stops_on_timeout_and_leaves_the_rest_pending`
    - status: pending
  - `AC-T10-9` — **Given** 设备离线期间删除了 2 条内容；**When** 设备重连；**Then** 中枢上这 2 条记录均为软删除，其他在线设备随之移除（**客户端侧**：离线期间的删除留在待发队列，重连后逐条补发；「其他在线设备随之移除」在 AC-T12-7 由接收方验证）
    - source: PRD §5 AC-24
    - verification: 同上文件（新增 `flush_delivers_pending_deletes_before_favorites`，中枢替身记录收到的 DELETE；`not_found_drops_the_pending_delete`）
    - status: pending
- `principle_check`: SRP：补发只做一件事，对账另起｜DIP：经 `ControlTransport` 缝依赖会话｜ISP：会话只暴露一个请求方法｜LoD：用例不碰传输

### T-11 重连对账

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/services/outbox_sync.dart（reconcile）`
- `stack`: flutter
- `responsibility`: 每次重连后与中枢对账，补齐离线期间的收藏变更与删除
- `interfaces`: `OutboxSync.reconcile() → Future<OutboxReconcileReport>`
- `dependencies`: T-10、T-7、T-13（删除经 `RemoveItem.applyRemote` 落到本地）；`cross_stack: true`（契约 §4.7、§4.8、§5 第 6、8、14 条）
- `protocol_affected`: `FAVORITES_QUERY`、`FAVORITES_SNAPSHOT`、`ERROR`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T11-1` — **Given** B 离线期间 A 收藏了 3 条、取消了 1 条（B 本地都持有这 4 条）；**When** B 重连；**Then** B 本地这 4 条的状态与中枢一致
    - source: PRD §5 AC-8
    - verification: `flutter test test/services/outbox_sync_test.dart`（新增 `reconcile_applies_pinned_and_unpinned_from_the_snapshot`）
    - status: pending
  - `AC-T11-2` — **Given** B 本地持有一条未收藏内容，A 收藏了它而 B 当时离线；**When** B 重连；**Then** B 显示为已收藏
    - source: PRD §5 AC-9
    - verification: 同上文件（新增 `reconcile_favorites_an_item_another_device_favorited`）
    - status: pending
  - `AC-T11-3` — **Given** A 离线期间收藏了 X（待补发），期间 B 取消了 X；**When** A 重连；**Then** A 先补发、后对账，最终 X 在中枢、A、B 上都是已收藏
    - source: PRD §5 AC-10
    - verification: 同上文件（新增 `onOnline_flushes_before_reconcile_and_leaves_pending_untouched`）
    - status: pending
  - `AC-T11-4` — **Given** 客户端连接的中枢对收藏清单查询回未知类型错误；**When** 客户端触发对账；**Then** 跳过本次对账并记日志，本地收藏照常可用，不报错不崩溃
    - source: PRD §5 AC-18
    - verification: 同上文件（新增 `reconcile_skips_on_schema_invalid_and_keeps_local_state`、`reconcile_skips_on_timeout`）
    - status: pending
  - `AC-T11-5` — 中枢没有该记录：收藏回 `NOT_FOUND`，保留为「仅本机收藏」，对账时不清除；删除回 `NOT_FOUND`，本地删除照常成立（见 AC-4）（**对账部分**：`localOnly` 的行在对账时保持不动）
    - source: PRD §8 E7
    - verification: 同上文件（新增 `reconcile_keeps_local_only_favorites`）
    - status: pending
  - `AC-T11-6` — 回放覆盖本地收藏：重连后中枢补推或回放一条本地已收藏、且线上为未收藏的记录时，不得把本地收藏改回未收藏（**对账部分**：待补发的行不被对账覆盖）
    - source: PRD §8 E8
    - verification: 同上文件（新增 `reconcile_never_touches_pending_rows`）
    - status: pending
  - `AC-T11-7` — 收藏清单查询失败：中枢回未知类型错误，或网络失败：跳过本次对账并记日志；本地状态不变；下次重连再试
    - source: PRD §8 E15
    - verification: 同上文件（新增 `reconcile_failure_leaves_local_state_untouched`）
    - status: pending
  - `AC-T11-8` — 删除的内容在其他设备上：本机删除并软删除成功后，在线的其他设备自动移除该内容，收藏随之消失；离线的设备在下次对账时移除（**对账部分**：快照 `deleted` 里的键在本机被删除，游标前移）
    - source: PRD §8 E17
    - verification: 同上文件（新增 `reconcile_removes_keys_from_the_deleted_feed`、`reconcile_advances_the_deleted_cursor`）
    - status: pending
  - `AC-T11-9` — 对账只在「重连成功后」与「启动时已在线」触发，不做定时轮询
    - source: PRD §9 AS-11；§3 P0-3
    - verification: `flutter test test/services/sync_session_test.dart`（新增 `reconcile_runs_once_per_successful_auth`：三次断线重连对应三次 `FAVORITES_QUERY`，在线期间零次）
    - status: pending
  - `AC-T11-10` — 对账结果写一行 pipeline 日志
    - source: PRD §3 P1-3
    - verification: `flutter test test/services/outbox_sync_test.dart`（新增 `logs_reconcile_summary_without_content`）
    - status: pending
  - `AC-T11-11` — **Given** B 离线期间 A 删除了 X，B 本地持有 X；**When** B 重连；**Then** B 本地不再显示 X
    - source: PRD §5 AC-25
    - verification: 同上文件（新增 `reconcile_removes_an_item_another_device_deleted`；界面上的计数变化在 AC-T13-3 验证）
    - status: pending
- `principle_check`: SRP：只读快照并应用｜DIP：经 `ControlTransport`｜简洁优先：一个方法 + 一张规则表｜精准修改：不改会话的既有收发

### T-12 实时变更广播处理与落地状态

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/services/remote_change_handler.dart + apps/qcopy_app/lib/services/broadcast_handler.dart + apps/qcopy_app/lib/services/mobile_broadcast_service.dart + apps/qcopy_app/lib/core/di/broadcast_providers.dart`
- `stack`: flutter
- `responsibility`: 把他机的收藏变更与删除、以及本机新落地内容的收藏状态写进本地
- `interfaces`: `RemoteChangeHandler.start(Stream<MessageEnvelope>)` / `.stop()`
- `dependencies`: T-9、T-5、T-13（删除经 `RemoveItem.applyRemote` 落到本地）；`cross_stack: true`（契约 §4.5、§4.6、§4.6b、§5 第 2、9、12、13 条）
- `protocol_affected`: `BROADCAST_PIN`、`BROADCAST_DELETE`、`BROADCAST_CLIP`
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T12-1` — **Given** A、B 都在线且都持有同一条内容；**When** A 收藏它；**Then** B 不做任何操作即显示为已收藏（**客户端侧**）
    - source: PRD §5 AC-7
    - verification: `flutter test test/services/remote_change_handler_test.dart`（新增 `broadcast_pin_from_another_device_favorites_the_local_row`、`own_broadcast_pin_is_ignored`）
    - status: pending
  - `AC-T12-2` — 新内容落地时中枢标记为已收藏：该条目在本设备首次落地即显示为已收藏，并进入「已收藏」分组（**应用部分**）
    - source: PRD §8 E16
    - verification: `flutter test test/services/desktop/broadcast_handler_test.dart`（新增 `lands_with_pinned_true_as_synced_favorite`；移动端管线在 `test/services/mobile_broadcast_service_test.dart` 同步补一例）
    - status: pending
  - `AC-T12-3` — 回放覆盖本地收藏：重连后中枢补推或回放一条本地已收藏、且线上为未收藏的记录时，不得把本地收藏改回未收藏（**落地路径**：已落地的行不重复落地）
    - source: PRD §8 E8
    - verification: `flutter test test/services/desktop/broadcast_handler_test.dart`（新增 `replayed_clip_does_not_clobber_a_local_favorite`）
    - status: pending
  - `AC-T12-4` — **Given** 用户在中枢上有 5 条收藏、并删除过 2 条内容；**When** 一台新设备完成配对并全量同步；**Then** 这 5 条内容在该设备上都显示为已收藏，删除过的 2 条不出现（**应用部分**：落地时保留 `pinned`）
    - source: PRD §5 AC-17
    - verification: 同上文件（新增 `full_sync_lands_favorites_and_skips_deleted`，与中枢 T-1 的回放测试对照）
    - status: pending
  - `AC-T12-5` — 两设备相反操作：中枢按到达顺序后写胜；待补发的本地变更在补发前不被中枢推送覆盖（见 AC-10、AC-11）（**广播处理部分**：`pin_sync = pending` 的行不应用 `BROADCAST_PIN`，留给补发）
    - source: PRD §8 E4
    - verification: `flutter test test/services/remote_change_handler_test.dart`（新增 `broadcast_pin_leaves_a_pending_row_untouched`）
    - status: pending
  - `AC-T12-6` — **Given** A、B 对同一条内容先后做了相反操作；**When** 两者都在线且对账完成；**Then** 中枢、A、B 三处状态一致，且等于最后到达中枢的那个状态（**客户端侧**：在线期间他机的 `BROADCAST_PIN` 覆盖本地状态并标 `synced`。PRD 把这一条的验证端记为 hub，本条是应用侧的补充验证）
    - source: PRD §5 AC-11
    - verification: 同上文件（新增 `opposite_changes_converge_to_the_last_broadcast`：本地已收藏 → 收到他机的取消 → 未收藏；反序亦然）
    - status: pending
  - `AC-T12-7` — **Given** A、B 都在线且都持有同一条内容，B 上已收藏；**When** A 删除它且撤销窗口结束；**Then** B 不做任何操作即不再显示该内容，收藏也随之消失（**客户端侧**：收到 `BROADCAST_DELETE` 后本地行删除并发 `ledger.removed`，不提供撤销）
    - source: PRD §5 AC-23
    - verification: 同上文件（新增 `broadcast_delete_from_another_device_removes_the_local_row`、`own_broadcast_delete_is_ignored`、`broadcast_delete_for_an_unknown_key_is_ignored`）
    - status: pending
  - `AC-T12-8` — 离线删除后又重新复制同一内容：待发队列里那条删除被撤回；联网后新复制的那条不被误删（**落地管线**：同键内容落地时移出待发删除）
    - source: PRD §8 E22
    - verification: `flutter test test/services/desktop/broadcast_handler_test.dart`（新增 `landing_a_key_with_a_pending_delete_withdraws_it`）；`test/services/mobile_broadcast_service_test.dart`（同一例）
    - status: pending
- `principle_check`: SRP：一个处理器只管「他机变了什么」，落地管线只管「新内容落地」｜OCP：新文件，不改既有管线的主流程｜DIP：订阅流，不依赖具体会话

### T-13 本地优先的删除

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/domain/usecases/remove_item.dart + apps/qcopy_app/lib/features/assistant/assistant_providers.dart + apps/qcopy_app/lib/features/files/file_list_providers.dart + apps/qcopy_app/lib/features/history/popup/history_popup_providers.dart`
- `stack`: flutter
- `responsibility`: 三个界面的删除统一走「本地删除与待发删除同事务落库」，撤销窗口与补发触发不变样
- `interfaces`:
  - `RemoveItem.deleteLocally(RecentItem) → Future<void>`
  - `RemoveItem.undo(RecentItem) → Future<void>`
  - `RemoveItem.applyRemote(String dedupHash) → Future<bool>`
  - 三个 notifier 的 `deleteItem(RecentItem)`（签名不变；聊天页另有 `undoDelete()`）
- `dependencies`: T-10、T-14（notifier 的删除路径在 T-14 接线之后才改）；`cross_stack: true`（契约 §4.3、§5 第 10、11 条）
- `protocol_affected`: `DELETE`
- `说明`: `DeleteItem`（只负责发 `DELETE` 帧）保留，由补发调用；三个 notifier 里各自的 `_sendRemoteDelete` 删除。本任务的 `applyRemote` 被 T-11（对账）与 T-12（实时广播）调用
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T13-1` — **Given** 设备 A 已配对在线，本地持有一条内容；**When** A 删除它且撤销窗口结束；**Then** 中枢上所有内容键与之相同的记录均为软删除，ACK 为 `accepted: true`（**客户端侧**：撤销窗口结束后触发补发，发出的 `DELETE` 帧里 `record_id` 是该条目的本地键）
    - source: PRD §5 AC-3
    - verification: `flutter test test/domain/usecases/remove_item_test.dart`（新增 `delete_locally_queues_the_item_key`）；`test/features/assistant/assistant_notifier_test.dart`（既有「撤销窗口结束后才发 DELETE」用例改写为「窗口结束后触发补发」，保持通过）
    - status: pending
  - `AC-T13-2` — 中枢没有该记录：收藏回 `NOT_FOUND`，保留为「仅本机收藏」，对账时不清除；删除回 `NOT_FOUND`，本地删除照常成立（见 AC-4）（**删除部分**：`NOT_FOUND` 移出待发队列，不影响本地删除的成立）
    - source: PRD §8 E7
    - verification: `flutter test test/services/outbox_sync_test.dart`（`not_found_drops_the_pending_delete`，与 AC-T10-9 共用）
    - status: pending
  - `AC-T13-3` — 删除一条已收藏的内容：本地删除后收藏随之消失，侧栏计数减 1，不留下孤立的待发收藏
    - source: PRD §8 E11
    - verification: `flutter test test/features/files/file_list_providers_test.dart`（新增 `deleting_a_favorite_lowers_the_count_and_pending_queue`；计数指「已收藏 (N)」分组头与收藏页的「N 项」，见 ARCH-AS-12）
    - status: pending
  - `AC-T13-4` — 撤销窗口内撤销删除：本地行还原，待发删除一并撤销，不会到达中枢
    - source: PRD §8 E23
    - verification: `flutter test test/domain/usecases/remove_item_test.dart`（新增 `undo_restores_the_row_and_withdraws_the_pending_delete`）；`test/features/assistant/assistant_notifier_test.dart`（新增 `undo_within_the_window_leaves_the_outbox_empty`）
    - status: pending
  - `AC-T13-5` — 删除过程中应用被杀：撤销窗口内被杀：重启并联网后删除照常到达中枢，没有撤销就是删；最终状态等于用户最后一次操作（**用例层**：窗口结束时触发一次补发；窗口内被杀则下次上线由 `onOnline` 补发）
    - source: PRD §8 E24
    - verification: `flutter test test/features/assistant/assistant_notifier_test.dart`（新增 `window_expiry_triggers_flush_once`；连续删除两条时前一条只触发一次）
    - status: pending
- `principle_check`: SRP：一个用例负责本机的删除与撤销｜DIP：依赖 `LocalStore` 与账本抽象｜OCP：notifier 的方法名与页面调用点不变｜精准修改：收敛三份重复的删除路径

### T-14 多界面状态一致与加载规则接入

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/features/assistant/assistant_providers.dart + apps/qcopy_app/lib/features/files/file_list_providers.dart + apps/qcopy_app/lib/features/history/popup/history_popup_providers.dart + apps/qcopy_app/lib/core/di/sync_providers.dart`
- `stack`: flutter
- `responsibility`: 让三个界面读到同一份收藏状态，并按新规则加载
- `interfaces`: 三个 notifier 的 `togglePin(RecentItem)`（签名不变）
- `dependencies`: T-9、T-8、T-10（`togglePin` 之后要触发 `outboxSync.flush()`）、T-15（同在 `file_list_page_shell_test.dart` 里追加用例）、T-17（「已收藏」顶层项的改动先进迭代分支）
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T14-1` — **Given** 聊天页、文件页、收藏页、⌘K 面板都已打开；**When** 在文件页收藏一条文本；**Then** 聊天页、收藏页与 ⌘K 面板的「收藏」tab 不经刷新即出现该条目
    - source: PRD §5 AC-12
    - verification: `flutter test test/features/files/file_list_providers_test.dart`、`test/features/assistant/assistant_notifier_test.dart`、`test/features/history/popup/history_popup_providers_test.dart`（各新增一例：向账本的 `favorites` 流注入一条变更，断言自己的 items 已更新；三例共用同一个 `RecentItem`）
    - status: pending
  - `AC-T14-2` — **Given** 一条收藏之后又落地了 300 条新内容；**When** 打开任意界面；**Then** 该收藏仍然可见，且位于「已收藏」分组（**应用部分**）
    - source: PRD §5 AC-13
    - verification: `flutter test test/features/assistant/assistant_notifier_test.dart`（新增 `loads_all_favorites_plus_recent_unpinned`，用具备 `FavoriteStore` 能力的内存替身）
    - status: pending
  - `AC-T14-3` — 没有任何收藏：收藏页、⌘K「收藏」tab 与手机「收藏」筛选显示收藏空状态；导航栏「已收藏」照常可进入（顶层项一律不带计数）；不出现空的「已收藏」分组头
    - source: PRD §8 E1
    - verification: 同上三个测试文件（各新增 `no_empty_favorites_header`）；`test/core/shell/shell_nav_rail_test.dart`（既有「顶层项不带计数」一组保持通过）
    - status: pending
  - `AC-T14-4` — 收藏数量超过加载上限：界面只加载最近的 1000 条收藏，其余保留在本地库；中枢状态不受影响（**应用部分**：notifier 只取前 1000 条收藏）
    - source: PRD §8 E14
    - verification: `flutter test test/features/files/file_list_providers_test.dart`（新增 `loads_at_most_the_favorite_cap`）
    - status: pending
  - `AC-T14-5` — **Given** 设备离线或未配对；**When** 用户点「收藏」；**Then** 界面立即显示已收藏（星标、分组、侧栏计数同步变化），没有错误提示；杀掉应用重开后仍是已收藏（**界面部分**：星标、分组与计数随账本的变更流自行更新，页面不需要重建设备树；「侧栏计数」如今指什么见 ARCH-AS-12）
    - source: PRD §5 AC-5
    - verification: `flutter test test/features/files/file_list_page_shell_test.dart`（新增 `favoriting_updates_the_star_group_and_count_in_one_frame`：对一条内容点收藏后只 `pump` 一次，星标与「已收藏」分组里的该条目即出现，分组头计数加 1）
    - status: pending
- `principle_check`: SRP：notifier 只做「读 + 订阅 + 就地更新」｜DIP：依赖账本与 store 抽象｜LSP：不具备新能力的替身退回旧规则｜OCP：不改页面

### T-15 文案与图标统一

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/presentation/shared/widgets/qcopy_favorite_mark.dart + apps/qcopy_app/lib/presentation/shared/widgets/qcopy_context_menu.dart + apps/qcopy_app/lib/presentation/shared/widgets/qcopy_item_row.dart + apps/qcopy_app/lib/features/files/widgets/file_preview_pane.dart + apps/qcopy_app/lib/features/history/summary/summary_card.dart + apps/qcopy_app/lib/l10n/app_zh.arb + apps/qcopy_app/lib/l10n/app_en.arb`
- `stack`: flutter
- `responsibility`: 一个词、一个图标、一种颜色，外加「仅本机收藏」角标与收藏空状态
- `interfaces`: `QCopyFavoriteMark({required pinned, required localOnly, required size, onToggle})`
- `dependencies`: T-8（角标读 `pinSync`）、T-17（两个 arb 与 `file_list_page_shell_test.dart` 都与它重叠，它的改动先进迭代分支）
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T15-1` — **Given** 界面语言为中文；**When** 打开任一含收藏入口的界面并展开菜单；**Then** 所有可见文字均为「收藏 / 取消收藏 / 已收藏」，不出现「置顶」；所有收藏图标均为星标
    - source: PRD §5 AC-14
    - verification: `flutter test`（新增 `test/l10n/favorites_wording_test.dart`：遍历两个 arb，断言这 11 个键的新值，且任一中文值都不含「置顶」）；`test/presentation/shared/widgets/qcopy_item_row_context_menu_test.dart`（星标断言）
    - status: pending
  - `AC-T15-2` — **Given** 界面语言为英文；**When** 同 AC-14；**Then** 文字均为 Favorite / Unfavorite / Favorites，不出现 Pin / Pinned
    - source: PRD §5 AC-15
    - verification: 同上 `favorites_wording_test.dart`（英文断言）
    - status: pending
  - `AC-T15-3` — 「仅本机收藏」标识：中枢已没有该记录时，星标右上角加一个空心圆点角标；提示文字与读屏标签注明「仅本机收藏，不会同步到其他设备」；列表排版不变
    - source: PRD §3 P1-1；UI 设计 §6
    - verification: `flutter test`（新增 `test/presentation/widgets/qcopy_favorite_mark_test.dart`：三种状态的图标、角标、Tooltip 与语义标签）
    - status: pending
  - `AC-T15-4` — 收藏空状态：各入口在无收藏时显示「还没有收藏内容」，副文案同时提到右键与长按
    - source: PRD §3 P1-2；UI 设计 §7
    - verification: `favorites_wording_test.dart`（`emptyPinnedTitle` / `emptyPinnedBody` 断言）；`test/features/files/file_list_page_shell_test.dart`（既有收藏空态用例保持通过）
    - status: pending
  - `AC-T15-5` — 在收藏页取消最后一条收藏：页面显示收藏空态；页面不跳转、不报错
    - source: PRD §8 E19
    - verification: `flutter test test/features/files/file_list_page_shell_test.dart`（新增 `unfavoriting_the_last_item_shows_the_empty_state`）
    - status: pending
  - `AC-T15-6` — 快捷键 Ctrl+P 不变，只改显示文字；改名后的文案同步到读屏标签
    - source: PRD §3 P0-6；§4 可访问性；§9 AS-8
    - verification: `flutter test test/presentation/widgets/qcopy_key_hint_test.dart`（既有快捷键列用例保持通过）；`qcopy_favorite_mark_test.dart`（语义标签）
    - status: pending
- `principle_check`: SRP：标记只有一处实现｜OCP：新组件替换调用点｜DIP：组件只依赖入参｜简洁优先：一个组件收敛 8 处

### T-16 手机端收藏筛选

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/features/assistant/assistant_state.dart + apps/qcopy_app/lib/features/assistant/assistant_providers.dart + apps/qcopy_app/lib/features/assistant/assistant_page.dart`
- `stack`: flutter
- `responsibility`: 手机聊天页能只看已收藏内容
- `interfaces`: `AssistantFilter.favorite`
- `dependencies`: T-14、T-15、T-13（同改 `assistant_providers.dart` 并在 `assistant_notifier_test.dart` 里追加用例，串行以免合并冲突）
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T16-1` — **Given** 手机端聊天页；**When** 在筛选菜单选「收藏」；**Then** 列表只显示已收藏内容，不再出现「最近」分组头；没有收藏时显示收藏空状态；再次选「收藏」回到「全部」
    - source: PRD §5 AC-16
    - verification: `flutter test test/features/assistant/assistant_notifier_test.dart`（新增 `favorite_filter_shows_only_favorites_and_intersects_with_query`、`favorite_filter_toggles_back_to_all`）；`test/features/assistant/assistant_page_test.dart`（新增 `favorite_filter_hides_the_recent_header`）
    - status: pending
  - `AC-T16-2` — 筛选与搜索词是「且」的关系
    - source: PRD §3 P0-7
    - verification: 同上 `favorite_filter_shows_only_favorites_and_intersects_with_query`
    - status: pending
- `principle_check`: SRP：筛选逻辑留在 notifier｜OCP：枚举加一值，过滤是纯函数｜精准修改：三个文件

### T-17 导航栏顶层「已收藏」与收藏页

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/core/router/{routes,app}.dart + apps/qcopy_app/lib/core/shell/{shell_mode,shell_nav_rail,shell_file_categories}.dart + apps/qcopy_app/lib/features/files/{file_list_page,file_view_options}.dart + apps/qcopy_app/lib/l10n/{app_zh,app_en}.arb`
- `stack`: flutter
- `responsibility`: 「已收藏」成为与「文件」平级的导航栏顶层项，点开是收藏页
- `dependencies`: 无
- `说明`: 2026-12-03 至 12-04 已在工作区实现并通过测试，**尚未提交**。本任务不写新功能，只负责把这部分改动带入迭代分支，并把验收证据登记到清单。它是第 0 批——必须在任何 worktree 开出来之前落到迭代分支
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T17-1` — **Given** 桌面或平板宽度的导航栏处于展开态；**When** 查看导航栏；**Then** 顶层依次为 聊天 / 文件 / 已收藏，设置在底部；选中「文件」时子项只有 全部内容 / 图片 / 文本 / 文件
    - source: PRD §5 AC-20
    - verification: `flutter test test/core/shell/shell_nav_rail_test.dart`（既有组 `已收藏 is a top-level tab, a peer of 文件`、`the rail 文件 tab lists the four categories with their counts`）
    - status: pending
  - `AC-T17-2` — **Given** 导航栏有 3 条已收藏内容（1 条文本、1 张图片、1 个文件）；**When** 点击「已收藏」；**Then** 页面列出这 3 条；在页面里取消收藏其中一条后，该条立即离开页面，计数变为 2；全部取消后显示收藏空态
    - source: PRD §5 AC-21
    - verification: `flutter test test/features/files/file_list_page_shell_test.dart`（既有 `the favorites route shows only the favorited clips`、`the favorites route with nothing favorited shows the favorites empty state`）；`test/presentation/routes_smoke_test.dart`（既有「点「已收藏」进入收藏页」）
    - status: pending
  - `AC-T17-3` — **Given** 窗口宽度在 480–640 之间（72px 图标栏）；**When** 查看导航栏；**Then** 仍能看到「已收藏」图标项，点击可进入收藏页
    - source: PRD §5 AC-22
    - verification: `flutter test test/core/shell/shell_nav_rail_test.dart`（既有 `the rail renders no count badge on any band` 组内的 `shell_nav_favorites` 断言）
    - status: pending
  - `AC-T17-4` — 同一文件在文件页与收藏页之间切换：两页显示一致的下载状态与进度；在一页开始下载，另一页立即可见（两页共用同一份列表状态）
    - source: PRD §8 E20；§9 AS-16
    - verification: `flutter test test/features/files/file_list_page_shell_test.dart`（新增 `download_progress_is_shared_between_files_and_favorites_pages`）
    - status: pending
  - `AC-T17-5` — 在收藏页搜索后再切到「文件」：搜索词随列表状态保留，文件页的搜索框回填该词，不出现「列表被看不见的词过滤」
    - source: PRD §8 E21；§9 AS-16
    - verification: `flutter test test/features/files/file_list_page_shell_test.dart`（新增 `favorites_page_shares_search_with_the_files_page`）
    - status: pending
- `principle_check`: SRP：可见范围是路由的属性｜OCP：复用 `FileListPage`，新页面只是多一个参数｜LSP：路由 → 标签页映射是纯函数

### T-18 收藏上限提示（P2，可在拆 issue 时裁掉）

- `task_name`: 收藏
- `module`: `apps/qcopy_app/lib/features/files/file_list_page.dart（「已收藏 (N)」分组头）+ apps/qcopy_app/lib/l10n/{app_zh,app_en}.arb`
- `stack`: flutter
- `responsibility`: 收藏达到安全上限时给出提示
- `dependencies`: T-14、T-15、T-17（`file_list_page.dart` 与两个 arb 都与它们重叠）
- `acceptance_criteria` / `acceptance_checklist`:
  - `AC-T18-1` — 收藏数量提示：收藏达到安全上限时在侧栏计数旁给出提示。本次不做批量整理功能
    - source: PRD §3 P2-1
    - verification: `flutter test`（新增 `test/features/files/file_list_page_shell_test.dart::favorite_cap_hint_shows_at_the_limit`）
    - status: pending
- `principle_check`: SRP：一个提示｜YAGNI：P2，可裁

## 6. 任务依赖图

```json
{
  "T-5": [], "T-6": [], "T-7": ["T-5"], "T-8": [],
  "T-9": ["T-8"],
  "T-10": ["T-9", "T-5", "T-6"],
  "T-11": ["T-10", "T-7", "T-13"],
  "T-12": ["T-9", "T-5", "T-13"],
  "T-13": ["T-10", "T-14"],
  "T-14": ["T-9", "T-8", "T-10", "T-15", "T-17"],
  "T-15": ["T-8", "T-17"],
  "T-16": ["T-14", "T-15", "T-13"],
  "T-17": [],
  "T-18": ["T-14", "T-15", "T-17"]
}
```

无环，关键路径 6 个任务（T-8 → T-9 → T-10 → T-14 → T-13 → T-11）。T-17 是**第 0 批**：它的工作区改动必须在任何 worktree 开出来之前落到迭代分支，否则 T-14、T-15、T-18 会和它改同一批文件。之后的第一批是 T-5、T-6、T-8。图里多出的几条边不是为了接口，而是因为两个任务会改同一个文件——T-5 与 T-7（`codec_roundtrip_test.dart`）、T-13 与 T-16（`assistant_providers.dart`）、T-14 与 T-15（`file_list_page_shell_test.dart`）——串行排列，免得各自的 PR 在合并时冲突。T-13 排在 T-14 之后，是因为三个 notifier 的删除路径要先有账本接线；T-11 与 T-12 的删除落地都调 `RemoveItem.applyRemote`，所以排在 T-13 之后。

## 7. SOLID 自检

- [x] SRP：每个模块一句话可述；补发（T-10）与对账（T-11）是两个方法、两个任务
- [x] LSP：`FavoriteStore` 可由内存替身实现；不具备该能力的 store 让界面退回旧规则，行为可预期
- [x] DIP：用例依赖 `LocalStore` / 账本抽象；`OutboxSync` 经 `ControlTransport` 缝依赖会话；内核零宿主依赖
- [x] ISP：`FavoriteStore` 只含收藏相关查询；沿用仓库「可选能力接口」的做法，不扩大 `LocalStore`
- [x] LoD：页面只调 notifier；notifier 调用用例与账本；用例不碰传输
- [x] OCP：新能力走新接口 / 新文件；既有页面的调用点（`togglePin`）签名不变
- [x] 简洁优先：待发队列由一列派生，不建队列表；对账放进同一个服务；标记收敛为一个组件
- [x] 精准修改：`task.module` 逐文件列出；T-13 把三个 notifier 各自的删除路径收敛成一个用例

三大编码原则：编码前思考（协议与状态的取舍均列出替代方案）；简洁优先（见上）；精准修改（见上）。

## 8. 假设清单

已由用户确认（2026-12-04 架构确认门）：AS-1（记录标识在中枢侧修复）、AS-3（最后到达中枢者胜）、AS-4（保留为「仅本机收藏」）、AS-10（应答回显 `record_id`）、ARCH-AS-1、ARCH-AS-2、ARCH-AS-3、ARCH-AS-4、ARCH-AS-5（发射 `BROADCAST_DELETE`）、ARCH-AS-6、ARCH-AS-7、ARCH-AS-9（`pin_sync` 列，待发队列由该列派生）、ARCH-AS-11（对账触发点是会话的「离线内容队列排空之后」这个回调，不做定时器）、ARCH-AS-12（「侧栏计数」的落点）、ARCH-AS-13（既有 `PinItem` 被 `ToggleFavorite` 取代后删除；三个 notifier 的 `togglePin` 方法名保持不变）。PRD 的 AS-8（快捷键 Ctrl+P 不变）与 AS-16（收藏页与文件页共用列表状态，已按此实现）随 UI 设计一并采用。

沿用 PRD 的待确认项：AS-9 收藏加载上限 1000 条（`kFavoriteLoadLimit`）。

随「删除与收藏对称」改写：

- ARCH-AS-10：客户端处理 `BROADCAST_DELETE`（原「不处理」随用户 2026-12-04 的决定作废）。

本方案新增（2026-12-05 用户在确认门说「下一步」后按推荐推进，未逐条确认；见协议契约 §9）：

- ARCH-AS-14：离线设备重连后补齐删除——对账快照带删除流，客户端保存删除游标。替代：不补齐（离线设备保留已被他机删除的内容）。
- ARCH-AS-15：仪表板 REST 删除不传播到设备（现状不变）。替代：REST 删除也传播。
- ARCH-AS-16：冲突规则对删除同样适用。替代：保护更新的副本（与 AS-3 相悖）。

