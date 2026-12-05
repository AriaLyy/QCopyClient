# 收藏迭代（2026-12）· 终审报告

- 角色：编排器（flutter-tdd-orchestration 全流程）
- 日期：2026-12-05 至 2026-12-06
- 结论：**通过**。T-1 至 T-18 全部完成、合并、验收勾选 89/89；三端测试全绿（唯一失败为已归档的既有环境性 flake）。**全部提交只在本地，未推送。**

## 交付与分支

| 仓库 | 分支 | 提交链（本地） |
| --- | --- | --- |
| 客户端 | `releases/20261205/1.4` | docs(`9862a8d`) → 内核 T-5/6/8/7(`dae656e`..`5a1c1a2`) → docs 勾选 → T-17(`c5759a6`) → 内核 dequeue(`dd95322` 经 `defba41`) → T-17 勾选 → 应用 merge(`1c2b810`) → 收尾(`c0bc3e4`) → docs 89/89(`e2e5bad`) |
| 客户端 | `feature/favorites-app` | T-9(`63b1913`) → T-15(`77489f6`) → T-10(`db7c965`) → T-14(`f68ec4c`) → T-13(`3e83997`) → T-11(`423a8f9`) → T-12(`1206086`) → T-12 补(`c0bc3e4`) → T-16+T-18(`1c2b810`) |
| 中枢 | `releases/20261205/2.2`（=`feature/favorites-hub`） | T-1(`51418b9`) → T-2(`6be1387`) → T-3(`2a19fdd`) → T-4(`af4c1f5`) |

最终全量验证（发布分支上）：内核 `dart test` **440 全绿**；应用 `flutter test` **1316 通过、~2 跳过、1 失败**；中枢 `cargo test --workspace` **50 个测试目标全绿**。

## 任务落点（18/18）

- **中枢 T-1..T-4**：内容键入库校验、PIN/DELETE 按键解析（NOT_FOUND 如实应答）、BROADCAST_PIN/DELETE 扇出、FAVORITES_QUERY/SNAPSHOT 对账。迁移 0011/0012（LF、无回填）。20 条验收全过。
- **内核 T-5..T-8**：编解码（dedup_hash/pinned/record_id/reason）、推送按 ts 认领、schema v3（pin_sync/pending_deletes/deleted_cursor + dequeue 原语）、FAVORITES_QUERY/SNAPSHOT 模型。22 个消息类型。
- **应用 T-9..T-18**：ToggleFavorite 本地优先、文案星标统一（QCopyFavoriteMark）、OutboxSync 补发（先删后藏、ts+record_id 认领、E5 重读）、三界面一致 + 删 PinItem、RemoveItem 删除统一（同事务、撤销撤回）、reconcile 对账（规则 8/14、游标）、RemoteChangeHandler 广播落地（规则 9/12/13、落地行中枢权威）、收藏筛选、上限提示。

## 偏离方案的实现决定（均已留档）

1. `LocalStore.getRecent` 名称冲突 → 单行查询名 `getRecentByKey`；`setCursor` 改 UPDATE 语义（防 deleted_cursor 重置，变异验证）。
2. 中枢迁移注释 `--`（SQLite 不认 `//`，healthz 5 测试曾红）。
3. 推送/控制应答认领：外来 ACK 丢弃后凭 PIN/DELETE 幂等性补发一次；超时不重试（E2）。
4. T-14 时序：PinItem 留到 T-14 换接后才删（issue 文字「T-9 删」被时序规则覆盖）。
5. reconcile 候选键 = 查询键 ∪ 快照 pinned（AC-9 语义），无本地行的键按规则 8 忽略；apply 用整行 upsert。

## 已知问题与遗留

- **环境性 flake（非本迭代引入，master 基线归档）**：聊天页入场淡入（时序）、download/errno 32（Windows 文件占用）、mobile_broadcast_service 个别用例并行负载下偶发（单跑全过）。
- **既有质量债（不属本迭代，建议另立任务）**：中枢 clippy 基线 ~74 条（含 `connection.rs:213` PROTO_MISMATCH 应答丢失的真缺陷）、fmt 基线 250 处、`sqlite_repos.rs` 超 1000 行；应用 analyze 4 条 warning。
- **真机验收**：跨设备实时/离线收敛的真机验证需用户发版后进行（PRD §9）。
- 证据：`D:\WeokSpace\QCopyClient-worktrees\_evidence\`（每任务 RED/GREEN/全量日志）。
