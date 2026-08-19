# Review Report — T-27 (#51)

- **PR**: #64 `[T-27] AndroidNotifications + 权限三态 + 进度通知 (#51)`
- **分支**: feature/51 → releases/20260818/1.1（squash）
- **merge_commit**: `3183be1865c75f3dcb0c1da3ea5c41ae2adefd21`
- **engineer_commits**: `5da36e0`（T-27 实现）+ `f0edfe9`（sync-merge 冲突解决）
- **日期**: 2026-08-19 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 85/85 独立复跑全绿；4 测试组逐组复跑 6+5+5+7=23；5 类场景（正常/输入校验空标题 ArgumentError/平台通道初始化失败/非法 JSON 容错/冷启动边界） |
| B | PRD 完善度 | 9/10 | PM 决议①冷启动进度通知（进度→完成/失败+重试 action）、决议③权限三态（降级横幅与设置页数据源）、US-T06 通知点击跳助手页定位全交付；真机弹窗行为正确归 T-37 |
| C | 技术方案一致 | 9/10 | `AndroidNotifications implements NotificationInterface`（内核 seam）+ 移动扩展面（taps/permissionStatus/showProgress…）；iOS 分支按架构落 DI 层 `_throwIosReserved()`；`mobileNotificationsProvider` 同实例转出；diff 仅 6 文件 +971/−16，内核/desktop 零改动 |
| D | 打回次数 | 10/10 | 首次评审通过（429 限额中断为外部事件，非质量打回） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 85/85 All tests passed |
| 逐 AC 组复跑 | AC-T27-1: 6/6 · AC-T27-2: 5/5 · AC-T27-3: 5/5 · AC-T27-4: 7/7 |
| diff 范围 vs release tip | 6 文件：android_notifications.dart(+429) / 测试(+467) / DI(+40/−16) / pubspec(+5) / Manifest(+6) / DI 测试(+40/−16) |
| 冲突标记检查 | 3 个曾 UU 文件 `<<<<<<<`/`>>>>>>>` 命中 0 |
| Manifest | `POST_NOTIFICATIONS` 已声明（Android 13+ API 33） |
| 结构 grep | `class AndroidNotifications implements NotificationInterface` ✅；三态 enum + `_mapPermission` ✅；DI 层 iOS throw ×7 ✅ |

## 冲突解决记录（sync-merge）

`git merge origin/releases/20260818/1.1` 产生 3 个 UU（T-26 与 T-27 同文件），union 策略解决，零功能丢失：

1. `di/platform_providers.dart`：T-26 keystore/clipboard 接线（`secureStorageBackendProvider` 子 seam）+ T-27 notification 接线全保留
2. `pubspec.yaml`：`flutter_secure_storage ^9.2.2` + `flutter_local_notifications ^19.2.1` 并集
3. `test/di/platform_providers_test.dart`：两组测试全保留

**命名勘误**：编排器派单指令中的 `mobileKeystoreProvider`/`mobileClipboardProvider` 在 T-26 实际代码中不存在（真实 DI 面为 `secureStorageBackendProvider` + `keystoreProvider`/`clipboardProvider`），工程师按实际代码做并集，未凭空新增——处置正确。

## AC 验收（Issue #51）

**AC 4/4 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 4 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T27-1 | ✅ | 6/6（notifyFile/cancelAll 契约）+ 全量 85/85 |
| AC-T27-2 | ✅ | 5/5（tap payload dedupHash/storageKey，冷启动重放两路径） |
| AC-T27-3 | ✅ | 5/5（三态 fake 权限通道）+ 代码 :56/:412 |
| AC-T27-4 | ✅ | 7/7（showProgress→complete/fail + 重试 action 序列） |

真机清单项（Android 13+ 首次弹窗行为、通知点击实际跳转）归 T-37 真机验收清单统一执行。

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #51 未触发自动关闭）。

## 打回记录

无（首次通过；429 限额中断一次，恢复后继续）。

## 遗留与移交

1. `flutter_local_notifications` 钉 `^19.2.1`（resolved 19.5.0）：20.x 需 Dart ^3.8/Flutter 3.32+，当前工具链 3.6.2/3.27.5-ohos 不满足；工具链升级时放宽并回归通知组
2. 通知点击"重试" action 已进入 `NotificationTap.isRetryAction` 事件流，重试逻辑消费方为 T-28 MobileSyncSession
3. 权限降级横幅/设置页数据源消费方为 T-36 设置页
4. iOS 分支 DI 层 throw（下迭代）
5. 批次 4（T-29/T-30/T-33/T-34/T-36）解锁条件：T-27+T-28 均合并——T-28 进行中

## 结论

**T-27 交付合格。批次 3 剩 T-28（#52）与 T-32（#53）进行中。**
