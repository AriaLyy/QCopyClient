# Review — Issue #104

T-104 桌面 resident 全链 · 分支 `feature/104` · merge → `releases/20261003/1.2` · Issue #104

## 任务

T-104 桌面 resident 接线:四个 kernel provider 的桌面臂合流进统一 DI(platform_providers),桌面广播管线 provider,main.dart 平台分派启动。

## 变更清单

| 文件 | 变更 |
|------|------|
| `core/di/platform_providers.dart` | keystore/clipboard/notification/mdns 四 provider 加 **desktop 臂**(kHostIsWindows/isMacOS 分派:SecureKeystore+SecureStorageKeychainBackend / PollingClipboard+WinPasteboardBackend / DesktopNotification+LocalNotifierBackend / BonjourMdns);iOS 保留臂不变;文档更新 |
| `core/di/desktop_providers.dart` | + `desktopBroadcastHandlerProvider`(BROADCAST_CLIP→去重→写剪贴板+通知,复用 broadcastIncoming/dedupGuard 共享件);trayControllerProvider 6 TODO 接通(T-103) |
| `lib/main.dart` | 重写为统一入口:桌面 `_initDesktopWindow`(resident 语义)+ `_initWindowsToasts`;runApp(QCopyApp)——桌面臂由 provider 内分派供出,无需 overrides 列表 |

## 设计说明

- **DI 合流形态**:公共 kernel provider 的唯一定义留在 platform_providers.dart,体内按平台分派(而非 Riverpod overrides 列表)——避免「同名 provider 双定义无法互相 override」的 Riverpod 实例标识问题;desktop_providers.dart 保留桌面专属面(tray/hotkey/autostart/broadcast 管线)。
- **桌面 resident 行为**:启动门(未配对→/pairing/guide;已配对→bootstrap)→sync_session(AUTH/重连/队列)→desktopBroadcastHandler(收广播写剪贴板+Toast)。
- **遗留**:桌面出站监听(ClipboardWatcher→PUSH)需要 session 暴露 OfflineQueue/PushFn 共享件,移动出站链(startup watcher)未在桌面激活——**桌面「复制即同步」出站方向待下一轮**;本轮桌面具备:配对/连接/接收写剪贴板/通知/列表/下载/设置/自启。

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T104-1 | 四 kernel provider 桌面臂合流,iOS 臂不变 | ✅ |
| AC-T104-2 | 桌面广播接收管线 provider | ✅ |
| AC-T104-3 | main 统一入口平台分派 | ✅ |
| AC-T104-4 | 全量 806/806 + analyze 0 | ✅ |
| AC-T104-5 | 桌面出站(复制→PUSH) | ⏭ 遗留(需 session 件共享),文档声明 |

## 结论

打回次数 0;桌面可用性 = Windows 优先(macOS 剪贴板/通知原生臂仍为占位,与合并前一致)。
