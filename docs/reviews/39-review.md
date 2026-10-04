# Review — Issue #39

T-39 DI 中性化重构 · 分支 `feature/39` · merge → `releases/20261003/1.2` · Issue #39

## 任务

T-39 平台实现中性化命名(Windows 切片第二任务,纯 rename,行为不变)。为 T-40~T-46 的 Windows 分派清障:消除 `Macos*` 前缀类名/文件名,在 DI 层落下 `kHostIsWindows` 分派点。

## 变更清单(全部 `git mv` + 引用替换,零逻辑改动)

| 旧 | 新 |
|----|----|
| `lib/platform/macos_clipboard.dart` `MacosClipboard` | `clipboard_poller.dart` `PollingClipboard` |
| `lib/platform/macos_hotkey.dart` `MacosHotkey` | `global_hotkey.dart` `GlobalHotkey` |
| `lib/platform/macos_mdns.dart` `MacosMdns` | `bonjour_mdns.dart` `BonjourMdns` |
| `lib/platform/macos_keystore.dart` `MacosKeystore` | `secure_keystore.dart` `SecureKeystore` |
| `lib/platform/macos_notification.dart` `MacosNotification` | `desktop_notification.dart` `DesktopNotification` |
| `lib/platform/macos_tray.dart` `MacosTray` | `status_item_tray.dart` `StatusItemTray` |
| `test/platform/macos_*_test.dart`(5 个) | 对应中性名 |

保留:`macos_autostart.dart`(macOS 特定 LaunchAgent 实现,Windows 平行文件 T-44 落地)、`pasteboard_backend.dart` / `keychain_backend.dart`(本就中性)。

`lib/di/platform_providers.dart`:库文档中性化 + 新增 `kHostIsWindows`(`Platform.isWindows`)作为 T-40~T-45 的分派点;各 provider docstring 标注对应 Windows 任务号。当前两臂同实现(Windows 专属实现按任务逐个落地),零行为变化。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T39-1 | 全仓无 `Macos{Clipboard,Hotkey,Mdns,Keystore,Notification,Tray}` 残留 | `grep -rn "Macos[A-Z]" lib test` 仅剩 `MacOsOptions`(flutter_secure_storage API)与 `macos_autostart.dart` | ✅ |
| AC-T39-2 | rename 全部走 `git mv`(历史可追) | `git status` 显示 R 状态 11 个文件 | ✅ |
| AC-T39-3 | 全量测试零回归 | desktop `flutter test` **306 passed**(与 T-38 基线一致);`dart analyze` error 0 | ✅ |
| AC-T39-4 | 分派骨架就位 | `kHostIsWindows` 常量 + 各 provider Windows 任务号标注 | ✅ |

## 结论

打回次数 0;纯结构性重构,306 测试全绿,后续 Windows 任务可直接在 provider 分派臂上落地。
