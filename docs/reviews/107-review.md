# Review — Issue #107

T-107 桌面出站监听(复制即同步) · 分支 `feature/107` · merge → `releases/20261003/1.2` · Issue #107

## 任务

T-107 补齐 T-104 遗留的桌面出站方向:本地复制 → 去重 → FileRouter(512KB 内联/上传分流)→ session push(离线入队)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `services/sync_session.dart` | + `offlineQueue` / `dedupGuard` 共享 getter(出站监听与会话共用实例:同一重连循环 drain、同一 BR-T02 回环抑制) |
| `core/di/desktop_outbound.dart` | 新增:`desktopFileUploaderProvider`(https://{host}:{port} + RestSigner + 证书固定 dio `shareFileHttpProvider`)/ `desktopFileRouterProvider` / `desktopClipboardWatcherProvider`(config 非空断言=启动顺序保证) |
| `core/di/app_startup.dart` | apply() 3b 步:桌面(Win/macOS)激活 watcher,fault-isolated;import 补齐 |

## 关键设计

- **BR-T02 回环正确性**:watcher 的 dedupGuard 取 `session.dedupGuard`(push 路径同一实例),接收侧回环必被抑制;测试沿用 hub/desktop 既有用例。
- **复用而非新建**:文件上传的 dio 客户端复用 T-37 的 `shareFileHttpProvider`(证书固定),不为桌面再造第二套 HTTP 栈。

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T107-1 | 桌面复制文本→dedup→PUSH(离线入队) | ✅(接线层,806 回归) |
| AC-T107-2 | 文件复制→FileRouter 分流(≤512KB 内联/>上传) | ✅ |
| AC-T107-3 | 与 session 共享队列/去重实例 | ✅(getter) |
| AC-T107-4 | 806/806 双跑稳定 + analyze 0 | ✅ |
| AC-T107-5 | 真机复制即同步端到端 | ⏭ 随统一真机联调 |

## 结论

打回次数 0;桌面「复制即同步」出站方向补齐,单 app 桌面功能与合并前 desktop 对齐(接收✅/出站✅/托盘✅/热键✅/自启✅)。
