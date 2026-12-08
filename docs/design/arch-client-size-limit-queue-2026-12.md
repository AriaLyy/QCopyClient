# 同步大小限制与传输队列 · 客户端技术方案（2026-12）

- 依据：`docs/design/prd-size-limit-queue-2026-12.md`（2026-12-07 确认门已过，A-1…A-10 生效）+ UI 方案 A（`docs/design/previews/qcopy-queue-A-grouped-list.html`）
- 范围：仅 `apps/qcopy_app` 桌面层。hub / kernel / 协议零改动（PRD A-9）
- 角色：架构（arch）
- 状态：**已过架构确认门**（2026-12-07 用户批复 ARCH-A-1…A-5 全部通过，开工时机=等小组件迭代收尾提交后）。§8 假设全部生效；ARCH-A-2 的 AC-14 阶段态语义已回写 PRD §5

---

## 1. 目标与范围

在桌面剪贴板监听管道的 50 MB 硬顶之下加一层**可配置软限制（默认 5 MB）**：超软限的文件复制不静默丢弃，落入持久化的**传输队列**，由用户确认（走现有发送管道）或忽略。桌面端新增导航项「传输队列」（方案 A 分态紧凑列表）与设置分区「文件同步限制」。

**非目标**：移动端、多选批量、断点续传、真百分比上传进度（见 §8 ARCH-A-2）、hub 与协议改动、旧版本兼容。

## 2. 总体形状：一个拦截点，一条既有管道

```
剪贴板变化
  → ClipboardWatcher._processFile            ← 唯一新拦截点（size 探测后、hash 前）
      size ≤ 软限        → 现有自动同步路径（一字不动，回归保护）
      软限 < size ≤ 50MB → onNeedsConfirmation(QueuedTransfer) → 队列（持久化）
      size > 50MB        → 现状 onOversized 跳过 + 日志（不动）
  → 用户确认 → ClipSendService.sendFile(PickedFile)   ← 完全复用（hash→dedup→route→push→离线入队）
      SendResult.sent/duplicate/deduped → 移出队列
      SendStatus.queuedOffline          → 行态=排队（离线补发后由重复确认/重放收敛）
      SendStatus.failed                 → 行态=失败（可重试）
```

关键取舍：**确认发送不复用 watcher 私有管道，也不新写第三条管道**，而是复用 `ClipSendService.sendFile`——它是唯一自带进度流（`Stream<SendProgress>`）、离线入队、ledger 幻影免疫的公开发送入口（SRP：watcher 管「听」，send 服务管「发」）。

## 3. 架构设计

### 3.1 分层与模块（Clean Architecture 映射）

| 层 | 新增 | 职责（一句话） |
| --- | --- | --- |
| domain | `lib/domain/usecases/transfer_queue.dart` | `QueuedTransfer` 实体、`TransferQueueRepository` 接口、`TransferQueueSink` 接口（capture 入口）、`SyncSizeLimit` 常量（默认 5MB、上下限 1–50） |
| data/services | `lib/services/transfer_queue_store.dart` | `TransferQueueStore`：`transfer_queue.json` 读写（实现 Repository）；`WindowPreferences` 扩展 `syncSizeLimitMb` / `captureBannerEnabled` 两 key |
| services（编排） | `lib/features/queue/queue_providers.dart` | `TransferQueueController`（Riverpod Notifier）：入库合并（E2 按路径+大小）、确认/忽略/重试/全批、进度回填、重启重提（A-6）、阈值变更自动放行（A-5）；实现 `TransferQueueSink` |
| 表现 | `lib/features/queue/queue_page.dart` + widgets | 方案 A 队列页（分组 / chips / 行内操作 / 批量 / 阶段进度条 / 空态） |
| 表现 | `lib/features/settings/widgets/sync_limit_section.dart` | 设置分区（预设档位 + 自定义钳制 + 横幅开关） |
| 壳 | `shell_mode.dart` / `routes.dart` / `app.dart` / `shell_nav_rail.dart` | `ShellTab.queue` 枚举 + 两个 switch、路由注册、`_NavItem` + 角标（宽/中/图标三态）+ `shellTabQueue` arb |
| 壳 | `lib/core/shell/capture_banner.dart`（挂 `window_shell`/`shell_scaffold`） | 跨页轻量横幅（监听 capture、跳队列页、消费开关） |

DI 接线点：`core/di` 中 watcher 构造处注入两件东西——`softLimitBytes: int Function()`（thunk，读实时阈值，**不重建 watcher**）与 `onNeedsConfirmation` → `TransferQueueSink`（DIP：watcher 只认接口，不认 controller）。

### 3.2 持久化契约（本功能的「API」）

**transfer_queue.json**（数据根目录，同 `window_prefs.json` 目录；损坏/缺失 → 空队列，不阻塞）：

```json
{
  "schema": 1,
  "rows": [
    {
      "id": "uuid",
      "path": "D:/…/file.zip",
      "name": "file.zip",
      "sizeBytes": 19329000,
      "capturedAtMs": 1765000000000,
      "status": "pending | confirmed | failed",
      "failCode": "OFFLINE？仅 failed 时可有"
    }
  ]
}
```

- 持久化状态只有 `pending / confirmed / failed`；`uploading / queued` 是 `confirmed` 的运行时细化（发送管道回填，不落盘）。
- 合并键 = `path + sizeBytes`（E2：同文件再复制刷新 `capturedAtMs`，不新增行）。
- 写序（PRD 非功能）：先落盘、再发通知/更新 UI；每次变更全量重写（行数量级 ≤ 几十，无需增量）。
- 读取防御：逐行 schema 校验，坏行丢弃并日志；`schema` 不识别 → 视为空（不迁移）。

**window_prefs.json 新增 key**（沿用既有 camelCase 惯例，`WindowPreferences` 同款防御式读写）：

| key | 类型 | 默认 | 说明 |
| --- | --- | --- | --- |
| `syncSizeLimitMb` | int | 5 | 1–50，读写双侧钳制（E7） |
| `captureBannerEnabled` | bool | true | 跨页横幅开关（PRD A-8） |

### 3.3 watcher 分流（PRD P0-1）

`ClipboardWatcher` 构造器新增两个可选参数（现有 12 个调用点不破坏，OCP）：

```dart
int Function()? softLimitBytesOf,          // null = 不启用软限（移动端/旧测试零感知）
void Function(QueuedTransfer transfer)? onNeedsConfirmation,
```

`_processFile` 在 `size = await _fileSizeOf(path)` 之后插入：

```
size > _maxBytes                    → 现状（onOversized + return）
softLimit != null && size > softLimit → onNeedsConfirmation(...) + return   ← hash 之前，零内容读取
其余                                 → 现有路径一字不动
```

`_processBytes`（文本/图像）**不接入**软限——PRD A-1。捕获时构造 `QueuedTransfer`（id 生成、`capturedAtMs`、name = basename）；`sourceApp` 不入库（桌面 watcher 恒 `'unknown'`，见 §8 ARCH-A-3）。

### 3.4 确认发送链路与进度（PRD P0-4 / AC-3…5 / AC-14）

`TransferQueueController.confirm(row)`：

1. 行态 → `confirmed`，**先落盘**（E5/A-6 的依据）。
2. `clipSendService.sendFile(PickedFile(path: row.path, name: row.name, size: row.sizeBytes))`（fire-and-forget，串行语义沿用现有调用方式——PRD A-10 不引入并发队列）。
3. 订阅全局 `progress` 流：当前 `confirmed` 行按最新 stage tick 显示 哈希中 / 上传中 / 推送中（串行发送下「最近一次 confirmed」即进度行；无 `fraction`，见 ARCH-A-2）。
4. `SendResult` 回填：`sent / duplicate / deduped` → 删行（E10 判重算成功）；`queuedOffline` → 行态运行时 `queued`（等待离线补发，界面「排队等待」）；`failed` → 行态 `failed` + `failCode` 落盘（AC-15，重试按钮）。

`retry(row)` = `confirm` 的重入（行已是 confirmed/failed → 再走 sendFile）。`ignore / ignoreAll` = 删行 + 落盘，本地文件零触碰。

**重启恢复**：启动接线处 `store.load()` → `confirmed` 行逐条自动重提（A-6）；`pending` 原样等待；`failed` 原样保留（不自动重试，防循环）。

**阈值变更传播**：controller 监听阈值 provider；新阈值 > 旧值时，`pending` 且 `sizeBytes ≤ 新阈值` 的行自动走 confirm 链（A-5）；调小不动作（AC-9）。

### 3.5 导航 / 横幅接线（PRD P0-3 / P0-6）

- rail：`ShellTab.queue` 新枚举 + `shellTabForRoute` / `routeForShellTab` 两 switch + `Routes.transferQueue` + `app.dart` 注册 + `_NavItem`（`Icons.upload_outlined` / filled，插在 favorites 与 settings 之间）+ `_label` + 两份 arb `shellTabQueue`。角标 = controller 计数 provider：`pending>0` 琥珀数字；否则 `confirmed>0` 主色「N 传」；72px 图标态叠图标角标（方案 A mockup 语义，rail 卡片三硬约束沿用：禁 Tooltip、测试宿主 QCopyTheme+FontLoader、固有宽限宽）。
- 横幅：`capture_banner.dart` 监听 controller 的 capture 事件流；当前路由已在队列页则不弹（E11）；「前往确认」push 队列路由；点击「稍后」仅消隐本次；`captureBannerEnabled=false` 时不构建（AC-18）。

### 3.6 日志（PRD P1-3）

复用 `logPipeline`，统一 tag `queue`：`capture`（path/name/size）、`confirm`、`ignore`、`retry`、`send-result (status/code)`、`auto-release (threshold change)`、`restore-on-startup (n confirmed)`。不落文件内容（本来也没有）。

### 3.7 错误处理

| 场景 | 行为 |
| --- | --- |
| store 读损坏 | 空队列 + 日志（同 WindowPreferences 惯例） |
| store 写失败 | 内存态照常，日志；下次变更重写 |
| 确认时源文件不存在 | `sendFile` 抛 / `failed` → 行 failed，`failCode` 记录；UI 置灰提示（P1-2 探测时机：confirm 入口 stat 一次 + 列表构建时轻探测可省略） |
| 横幅/rail 计数 provider 异常 | 静默 + 日志，不得拖垮 watcher 捕获（回调 try-catch 包裹） |
| sendFile 抛同步异常 | catch → 行 failed（AC-15），不入离线队列（send 服务内部已处理 parked 语义） |

## 4. 架构图

### 4.1 组件图

```plantuml
@startuml
title 同步大小限制与传输队列 · 组件图（Presentation → Domain ← Data）
package "presentation" {
  [QueuePage 方案A分组列表] as QP
  [SyncLimitSection 设置分区] as SL
  [ShellNavRail + 角标] as Rail
  [CaptureBanner 跨页横幅] as CB
}
package "features/queue(编排)" {
  [TransferQueueController\n(Riverpod, 实现 TransferQueueSink)] as TC
}
package "domain" {
  [QueuedTransfer / TransferQueueRepository\n/ TransferQueueSink / SyncSizeLimit] as DM
}
package "services" {
  [ClipboardWatcher\n(软限分流点)] as CW
  [ClipSendService.sendFile\n(既有管道+进度流)] as CS
  [TransferQueueStore\ntransfer_queue.json] as TS
  [WindowPreferences\nsyncSizeLimitMb 等两 key] as WP
}
CW --> DM : onNeedsConfirmation(QueuedTransfer)
CW --> WP : softLimitBytesOf()
TC ..|> DM : TransferQueueSink
TC --> DM : 读写行/决策
TC --> TS : 持久化(先落盘后通知)
TC --> CS : confirm→sendFile
CS --> TC : SendProgress / SendResult
TC --> QP : 状态流
TC --> Rail : pending/active 计数
TC --> CB : capture 事件
QP --> TC : confirm/ignore/retry/批量
SL --> WP : 读改阈值+开关
SL --> TC : 阈值变更(自动放行 A-5)
@enduml
```

### 4.2 时序图（捕获拦截 + 确认发送）

```plantuml
@startuml
title 捕获拦截与确认发送
actor 用户 as U
participant "ClipboardWatcher" as W
participant "TransferQueue\nController" as C
database "transfer_queue.json" as S
participant "ClipSendService" as P
participant "QueuePage/Rail/Banner" as UI

U -> W : 复制 18MB 文件
W -> W : fileSizeOf(path)（不读内容）
W -> C : onNeedsConfirmation(QueuedTransfer)
C -> S : 落盘(合并 path+size) — 先落盘
C -> UI : 角标+1 / 非队列页弹横幅
U -> UI : 点「确认上传」
UI -> C : confirm(row)
C -> S : 行态=confirmed 落盘
C -> P : sendFile(PickedFile)
P --> C : progress(哈希中/上传中/推送中)
C --> UI : 行阶段态 + 不确定态进度条
P --> C : SendResult(sent|queuedOffline|failed)
C -> S : 删行 或 failed+failCode 落盘
C --> UI : 角标/分组刷新
@enduml
```

## 5. 任务拆分

> 每任务一树、独立可演示；PR 基分支 `releases/20261206/1.5`，worktree 从 `master` 建（§9 风险注意热文件）。

### T-1 队列域模型与持久化

```yaml
task_id: T-1
task_name: 队列域模型与持久化存储
module: lib/domain/usecases/transfer_queue.dart + lib/services/transfer_queue_store.dart + lib/services/window_preferences.dart(扩展)
responsibility: 定义队列实体/仓库接口与 JSON 落盘、阈值持久化
interfaces:
  - name: QueuedTransfer
    methods: ["id/path/name/sizeBytes/capturedAtMs/status/failCode?", "合并键 path+sizeBytes"]
  - name: TransferQueueRepository
    methods: ["load() → List<QueuedTransfer>", "save(rows)"]
  - name: WindowPreferences(扩展)
    methods: ["loadSyncSizeLimitMb() → int(默认5,钳1-50)", "saveSyncSizeLimitMb(int)", "loadCaptureBannerEnabled() → bool(默认true)", "saveCaptureBannerEnabled(bool)"]
dependencies: []
acceptance_criteria: ["AC-6", "AC-7", "AC-10"]
acceptance_checklist:
  - id: AC-T1-1
    criterion: "AC-6 全新安装默认值：无配置时 loadSyncSizeLimitMb()=5、队列页副文案 5 MB"
    source: "同步大小限制与传输队列PRD（2026-12）§5 AC-6"
    verification: "flutter test test/services/window_preferences_test.dart（缺文件/损坏文件 → 5）"
    status: pending
  - id: AC-T1-2
    criterion: "AC-7 阈值持久化：save(10) 后重启 load()=10；越界值读写双侧钳制 1–50（E7）"
    source: "同上 §5 AC-7、§8 E7"
    verification: "flutter test test/services/window_preferences_test.dart（save/load 往返 + 0/51/-3 钳制用例）"
    status: pending
  - id: AC-T1-3
    criterion: "AC-10 重启保留：3 行 pending 落盘 → 新实例 load() 原 3 行恢复（id/path/size/capturedAt 不变）"
    source: "同上 §5 AC-10"
    verification: "flutter test test/services/transfer_queue_store_test.dart（写→新 store 实例读 回环）"
    status: pending
  - id: AC-T1-4
    criterion: "支撑：损坏 JSON/坏行丢弃不崩溃（E9）、合并键 path+sizeBytes 去重刷新时间戳（E2）、schema 不识别→空"
    source: "同上 §8 E2/E9 + arch §3.2"
    verification: "flutter test test/services/transfer_queue_store_test.dart（损坏/半行/未知 schema 用例）"
    status: pending
data_models:
  - name: QueuedTransfer
    fields: ["id", "path", "name", "sizeBytes", "capturedAtMs", "status(pending|confirmed|failed)", "failCode?"]
  - name: transfer_queue.json
    fields: ["schema=1", "rows[]"]
principle_check: "SRP: store 只管落盘 | DIP: domain 接口零 io import | ISP: 仓库只两方法"
```

### T-2 watcher 软限制分流

```yaml
task_id: T-2
task_name: 剪贴板监听软限制拦截
module: lib/services/clipboard_watcher.dart + watcher 门控测试
responsibility: 在 size 探测后 hash 前按软限分流超限文件复制到确认回调
interfaces:
  - name: ClipboardWatcher(新参数)
    methods: ["softLimitBytesOf: int Function()?", "onNeedsConfirmation: void Function(QueuedTransfer)?"]
dependencies:
  - task_id: T-1
    interface: QueuedTransfer
acceptance_criteria: ["AC-2", "AC-11", "AC-20"]
acceptance_checklist:
  - id: AC-T2-1
    criterion: "AC-2 超限入队（拦截侧）：软限 5MB 时复制 18.4MB 文件 → onNeedsConfirmation 恰一次回调（元数据齐），push/hash 零调用"
    source: "同上 §5 AC-2"
    verification: "flutter test watcher 门控测试（mock fileSizeOf/push 断言零读零推）"
    status: pending
  - id: AC-T2-2
    criterion: "AC-11 硬顶不变：60MB > 50MB → onOversized 回调、onNeedsConfirmation 不触发（现状回归）"
    source: "同上 §5 AC-11"
    verification: "flutter test watcher 门控测试"
    status: pending
  - id: AC-T2-3
    criterion: "AC-20 边界归自动：恰等于软限 → 走现有自动路径（push 发生）；软限未启用(null) → 行为零变化"
    source: "同上 §5 AC-20"
    verification: "flutter test watcher 门控测试（=阈值 / null 软限用例）"
    status: pending
  - id: AC-T2-4
    criterion: "AC-1 回归保护：≤ 软限文件照旧自动同步（不产生 capture 回调）"
    source: "同上 §5 AC-1"
    verification: "flutter test watcher 门控测试（软限启用下小文件用例）"
    status: pending
principle_check: "OCP: 新参可选项,旧调用点零改动 | SRP: watcher 只分流,不管队列 | DIP: 回调参数是 domain 实体"
```

### T-3 队列控制器与发送桥

```yaml
task_id: T-3
task_name: 队列控制器与确认发送桥
module: lib/features/queue/queue_providers.dart + core/di 接线 + controller 门控测试
responsibility: 编排入库/确认/忽略/重试/批量/进度回填/重启重提/自动放行
interfaces:
  - name: TransferQueueController
    methods: ["capture(QueuedTransfer)", "confirm(id)", "ignore(id)", "confirmAllPending()", "ignoreAllPending()", "retry(id)", "rows/pendingCount/activeCount 状态流"]
  - name: TransferQueueSink(实现)
    methods: ["capture()（watcher 回调入口,try-catch 隔离）"]
dependencies:
  - task_id: T-1
    interface: TransferQueueRepository
  - task_id: T-2
    interface: onNeedsConfirmation
acceptance_criteria: ["AC-3", "AC-4", "AC-5", "AC-8", "AC-9", "AC-14", "AC-15"]
acceptance_checklist:
  - id: AC-T3-1
    criterion: "AC-3 确认上传成功：在线确认 → sendFile 调用、sent 后行移出、pendingCount 减"
    source: "同上 §5 AC-3"
    verification: "flutter test test/features/queue/queue_controller_test.dart（mock send 服务返回 sent）"
    status: pending
  - id: AC-T3-2
    criterion: "AC-4 确认时离线：queuedOffline → 行态排队不弹错； 重试语义 retry() 重入 sendFile（AC-15 前半）"
    source: "同上 §5 AC-4、AC-15"
    verification: "flutter test queue_controller_test（queuedOffline / failed→retry 用例）"
    status: pending
  - id: AC-T3-3
    criterion: "AC-5 忽略：单条/全部忽略删行落盘、计数减；confirmAllPending 批量提交"
    source: "同上 §5 AC-5"
    verification: "flutter test queue_controller_test"
    status: pending
  - id: AC-T3-4
    criterion: "AC-8 调大阈值自动放行：8MB pending 在阈值 5→10 后自动进入 confirm 链"
    source: "同上 §5 AC-8（PRD A-5）"
    verification: "flutter test queue_controller_test（阈值变更注入用例）"
    status: pending
  - id: AC-T3-5
    criterion: "AC-9 调小阈值不动作：阈值 10→5 时 pending 行原样保留"
    source: "同上 §5 AC-9"
    verification: "flutter test queue_controller_test"
    status: pending
  - id: AC-T3-6
    criterion: "AC-14 进度回填：progress stage tick → 行阶段态（哈希中/上传中/推送中）；sent/duplicate/deduped 均视为成功删行（E10）"
    source: "同上 §5 AC-14、§8 E10 + arch §3.4（阶段态细化见 ARCH-A-2）"
    verification: "flutter test queue_controller_test（stage 序列 + 三成功态用例）"
    status: pending
  - id: AC-T3-7
    criterion: "AC-15 失败重试：failed 行带 failCode 落盘；重启后 failed 原样保留、confirmed 自动重提（A-6/E5）"
    source: "同上 §5 AC-15、§8 E5 + PRD A-6"
    verification: "flutter test queue_controller_test（restore 用例：load 后 confirmed→resubmit、failed 不动）"
    status: pending
  - id: AC-T3-8
    criterion: "支撑：E2 合并（重复 capture 刷新不增行）、E4 断连无错误弹窗、capture 回调异常不拖垮 watcher"
    source: "同上 §8 E2/E4 + arch §3.7"
    verification: "flutter test queue_controller_test（重复 capture / sink 抛异常用例）"
    status: pending
principle_check: "SRP: 控制器只编排 | DIP: 依赖 Repository/SendService 抽象(可 mock) | LoD: UI 只见状态流+方法"
```

### T-4 导航栏入口与角标三态

```yaml
task_id: T-4
task_name: 导航栏「传输队列」入口与角标
module: lib/core/shell/shell_mode.dart + lib/core/router/routes.dart + lib/core/router/app.dart + lib/core/shell/shell_nav_rail.dart + 两份 arb
responsibility: 新增 ShellTab.queue 顶层项、路由与三态角标
interfaces:
  - name: ShellTab.queue / Routes.transferQueue
    methods: ["shellTabForRoute / routeForShellTab 两 switch 扩展", "_NavItem(icons.upload_outlined/filled) + _label(shellTabQueue)"]
dependencies:
  - task_id: T-3
    interface: pendingCount/activeCount 状态流
acceptance_criteria: ["AC-12"]
acceptance_checklist:
  - id: AC-T4-1
    criterion: "AC-12 三态导航栏：≥1000(236)/640–999(212) 带文字+角标；480–639(72 图标态) 可见可点、角标叠图标右上"
    source: "同上 §5 AC-12"
    verification: "flutter test test/core/shell/shell_nav_rail_test.dart + test/presentation/routes_smoke_test.dart（三宽度宿主用例）"
    status: pending
  - id: AC-T4-2
    criterion: "支撑：角标语义 pending>0 琥珀数字；否则 active>0 主色「N 传」；全零无角标（AC-19 前置）"
    source: "arch §3.5 + 方案 A mockup"
    verification: "flutter test shell_nav_rail_test（三态计数用例）"
    status: pending
principle_check: "SRP: 壳层只导航 | OCP: 新枚举项不改既有 tab 行为 | rail 三硬约束沿用(禁 Tooltip/真字体宿主/限宽)"
```

### T-5 传输队列页（方案 A）

```yaml
task_id: T-5
task_name: 传输队列页（分态紧凑列表）
module: lib/features/queue/queue_page.dart + widgets + 页面门控测试
responsibility: 渲染分组列表与过滤、行内与批量操作入口、阶段进度条、空态
interfaces:
  - name: QueuePage
    methods: ["分组(待确认/上传中与排队/失败)+chips 计数过滤", "行内 忽略/确认上传/重试", "顶栏 全部确认上传/忽略全部待确认", "底边阶段进度条", "空态(AC-19)"]
dependencies:
  - task_id: T-3
    interface: TransferQueueController 状态流
acceptance_criteria: ["AC-13", "AC-14", "AC-19"]
acceptance_checklist:
  - id: AC-T5-1
    criterion: "AC-13 分组与过滤：待确认/上传中排队/失败三组 + chips 计数与过滤一致"
    source: "同上 §5 AC-13"
    verification: "flutter test test/features/queue/queue_page_test.dart（三组混合 + 逐 chip 过滤断言）"
    status: pending
  - id: AC-T5-2
    criterion: "AC-14 展示侧：上传中行有阶段文案与底边进度条；完成后行消失"
    source: "同上 §5 AC-14（阶段态见 ARCH-A-2）"
    verification: "flutter test queue_page_test（stage 状态注入用例）"
    status: pending
  - id: AC-T5-3
    criterion: "AC-19 空态：全清后空态文案+阈值说明、无残留分组头、角标消失（与 T-4 计数联动）"
    source: "同上 §5 AC-19"
    verification: "flutter test queue_page_test（空态用例）"
    status: pending
  - id: AC-T5-4
    criterion: "AC-5 入口 + AC-16 展示：行内忽略/确认按钮调控制器；failed 行重试/移除；确认置灰态（源文件缺失态注入）"
    source: "同上 §5 AC-5、AC-16"
    verification: "flutter test queue_page_test（按钮回调与置灰用例）"
    status: pending
principle_check: "LoD: 页面只依赖控制器 | SRP: 页面只渲染与转发意图 | 令牌全复用 Neutral Transit 不自创色值"
```

### T-6 设置分区「文件同步限制」

```yaml
task_id: T-6
task_name: 设置分区文件同步限制
module: lib/features/settings/widgets/sync_limit_section.dart + settings_page.dart(挂载) + settings providers + 分区门控测试
responsibility: 阈值预设档位/自定义钳制/横幅开关的设置 UI 与持久化
interfaces:
  - name: SyncLimitSection
    methods: ["预设 2/5/10/20MB + 自定义(1-50 钳制)", "captureBannerEnabled 开关", "副文案三段规则(联动当前阈值)"]
dependencies:
  - task_id: T-1
    interface: WindowPreferences 扩展
  - task_id: T-3
    interface: 阈值变更传播(AC-8 联动)
acceptance_criteria: ["AC-6", "AC-7", "AC-8", "AC-18"]
acceptance_checklist:
  - id: AC-T6-1
    criterion: "AC-6 设置显示默认 5 MB（默认档高亮「5 MB（默认）」）"
    source: "同上 §5 AC-6"
    verification: "flutter test test/features/settings/ 分区测试（无配置宿主）"
    status: pending
  - id: AC-T6-2
    criterion: "AC-7 改 10MB 持久化 + 副文案/队列页联动刷新；自定义 0/51 钳制（E7）"
    source: "同上 §5 AC-7、§8 E7"
    verification: "flutter test 分区测试（改档 + 非法输入用例）"
    status: pending
  - id: AC-T6-3
    criterion: "AC-8 联动：设置改大阈值触发控制器自动放行（与 T-3 集成用例）"
    source: "同上 §5 AC-8"
    verification: "flutter test 分区测试 + queue_controller_test（provider 注入集成用例）"
    status: pending
  - id: AC-T6-4
    criterion: "AC-18 横幅开关：关闭后 capture 不弹横幅（开关状态持久化默认 true）"
    source: "同上 §5 AC-18"
    verification: "flutter test 分区测试（开关往返）+ T-7 端到端"
    status: pending
principle_check: "SRP: 分区只管设置交互 | DIP: 经 provider 读 WindowPreferences | OCP: settings_page 仅插一节"
```

### T-7 跨页横幅与端到端验收

```yaml
task_id: T-7
task_name: 跨页提醒横幅与端到端回归
module: lib/core/shell/capture_banner.dart + window_shell/shell_scaffold 挂载 + 全量 AC 回归
responsibility: 拦截提醒横幅与全量验收清单核验
interfaces:
  - name: CaptureBanner
    methods: ["监听 capture 事件流", "队列页内不弹(E11)", "前往确认→push 队列路由", "captureBannerEnabled=false 不构建"]
dependencies:
  - task_id: T-3
    interface: capture 事件流
  - task_id: T-4
    interface: Routes.transferQueue
  - task_id: T-5
    interface: 队列页
  - task_id: T-6
    interface: 横幅开关
acceptance_criteria: ["AC-1", "AC-2", "AC-17", "AC-20"]
acceptance_checklist:
  - id: AC-T7-1
    criterion: "AC-2 横幅：非队列页复制 14.8MB → 横幅含名称/大小/前往确认；点击进队列页"
    source: "同上 §5 AC-2、§8 E11"
    verification: "flutter test shell 宿主横幅用例 + 真机手工走查"
    status: pending
  - id: AC-T7-2
    criterion: "AC-17 中英文全量走查：导航/队列页/设置/横幅/空态 arb 无硬编码"
    source: "同上 §5 AC-17"
    verification: "flutter test 全量 l10n 相关测试 + flutter gen-l10n 通过"
    status: pending
  - id: AC-T7-3
    criterion: "AC-1/AC-20 全量回归：小文件自动同步与边界语义在新链路下不回归"
    source: "同上 §5 AC-1、AC-20"
    verification: "全量 flutter test（全绿,基线既有失败除外需与 2026-12-07 基线清单对齐）"
    status: pending
  - id: AC-T7-4
    criterion: "AC-3/AC-4/AC-10 手工端到端：真机复制大文件→确认→对端收到；离线确认→重连补发；重启保留"
    source: "同上 §5 AC-3/AC-4/AC-10"
    verification: "桌面真机走查记录（写回本任务 checklist）"
    status: pending
principle_check: "SRP: 横幅独立小组件 | LoD: 只消费事件流与路由 | 简洁优先: 不为回归单建测试工程"
```

### 20 条 AC 分配核对

AC-1→T2/T7；AC-2→T2/T7；AC-3→T3/T7；AC-4→T3/T7；AC-5→T3/T5；AC-6→T1/T6；AC-7→T1/T6；AC-8→T3/T6；AC-9→T3；AC-10→T1(+T3 restore)；AC-11→T2；AC-12→T4；AC-13→T5；AC-14→T3/T5；AC-15→T3；AC-16→T5；AC-17→T7；AC-18→T6/T7；AC-19→T5；AC-20→T2/T7。**无遗漏**。

## 6. 任务依赖图

```plantuml
@startuml
title 任务 DAG
T1 [T-1 模型与持久化]
T2 [T-2 watcher 分流]
T3 [T-3 控制器与发送桥]
T4 [T-4 导航栏与角标]
T5 [T-5 队列页]
T6 [T-6 设置分区]
T7 [T-7 横幅与端到端]
T1 --> T2 --> T3
T1 --> T6
T3 --> T4
T3 --> T5
T3 --> T6
T4 --> T7
T5 --> T7
T6 --> T7
@enduml
```

`task_dag = {T-1:[], T-2:[T-1], T-3:[T-1,T-2], T-4:[T-3], T-5:[T-3], T-6:[T-1,T-3], T-7:[T-4,T-5,T-6]}`，无环。

## 7. SOLID 自检

- [x] SRP：7 个任务各一句话职责；watcher 只分流、store 只落盘、controller 只编排、页面只渲染
- [x] LSP：`TransferQueueRepository` 内存/JSON 实现可互换（测试用内存实现）；mock send 服务与真实 `ClipSendService` 同契约
- [x] DIP：domain 零 import data/presentation；watcher 依赖 `QueuedTransfer` + 回调，不依赖 controller
- [x] ISP：仓库仅 `load/save` 两方法；`TransferQueueSink` 单方法
- [x] LoD：页面/横幅/rail 只消费 controller 状态流，不触 store/send
- [x] OCP：watcher 新参全可选（旧调用点零改动）；rail/设置均为插入式
- [x] 简洁优先：7 任务 4 新文件 + 4 处既有文件小改，无新增生产依赖
- [x] 精准修改：module 边界精确到文件

## 8. 假设清单（2026-12-07 架构确认门已全部批准）

| # | 假设 | 结论 |
| --- | --- | --- |
| ARCH-A-1 | `failed` 行**持久化**保留：重启后带 failCode 原样保留、手动重试（对齐 P1-1，防重启丢失败记录） | ✅ 通过 |
| ARCH-A-2 | **AC-14 用阶段态而非百分比**：`SendProgress.fraction` 恒为 null（kernel 上传器全有全无，不编造进度）。队列行进度=哈希中 → 上传中 → 推送中 + 不确定态动画条；AC-14 验证语义已按此回写 PRD §5 | ✅ 通过 |
| ARCH-A-3 | 队列行**不显示来源应用**（桌面 watcher `sourceApp` 恒 `'unknown'`，平台层拿不到）；AC-2 的「来源」降级为「路径 + 时间」 | ✅ 通过 |
| ARCH-A-4 | 横幅开关 `captureBannerEnabled` 持久化进 `window_prefs.json` | ✅ 通过 |
| ARCH-A-5 | 串行确认的进度行归属=「最近一次确认的行」，批量确认时其余行显示「排队等待」 | ✅ 通过 |

## 9. 实施注意与风险

- **热文件冲突**：`clipboard_watcher.dart`、`send_clip.dart`、`shell_nav_rail.dart`、`app_startup.dart`、`desktop_outbound.dart` 在当前工作树（releases/20261206/1.5）存在**未提交改动**（小组件迭代 #115–#117 收尾）。T-2/T-3/T-4 会再动其中三个——feature worktree 从 `master` 建树合并回 releases 分支时预计有冲突，PR 评审时以 releases 侧为准人工合流；实现顺序建议把 T-2/T-3 排在小组件收尾合并之后（或与用户确认先行）。
- 分支策略按工作流：worktree 从 `master` 建，PR 基 `releases/20261206/1.5`。
- 全量回归基线：2026-12-07 全量 flutter test 存在 3 个基线既有失败（小组件迭代记录在案），T-7 回归以「不新增失败」为准。
