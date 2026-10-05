# Review — Issue #97 + #99

T-97 desktop 臂迁移+DI 合流 · T-99 l10n 并入 · 分支 `feature/97` · merge → `releases/20261003/1.2` · Issue #97/#99

## 任务

单 app 合并第二波:desktop 14 平台实现 + 4 services + history/files/pairing_guide 页面迁入 qcopy_app;desktop_providers DI 合流;l10n 双键系并入(mobile 194 基 + desktop 140 独有键)。desktop settings 子树留 T-102 重迁(与 mobile settings provider 体系冲突,见移交)。

## 变更清单

| 树 | 内容 |
|----|------|
| `lib/platform/desktop/`(14) | pasteboard/win_pasteboard/clipboard_poller/bonjour_mdns/keychain_backend/secure_keystore/desktop_notification/local_notifier_backend/global_hotkey/hotkey_accelerator/status_item_tray/windows_tray/macos_autostart/windows_autostart |
| `lib/services/`(+4) | clipboard_watcher(出站)/broadcast_handler/tray_controller/tray_l10n |
| `lib/features/{history/popup,files,pairing/guide}` | desktop 三页(含 widgets/providers/state) |
| `lib/core/di/desktop_providers.dart` | 桌面 10 provider(作 `desktopPlatformOverrides` 供 main 分派;settings 相关 provider 留 T-102) |
| `lib/core/theme` | QCopyTypography 补桌面字号段(displaySm24/bodyMd14/bodySm12/caption11/monoMd13/titleLg20/titleMd16/titleSm14);elevation2Light 加可选 Brightness 参数 |
| `lib/l10n` | +140 desktop 独有键(en/zh);12 同名键保留 mobile 文案(逐条 diff 同义:settingsTitle/HostLabel/HostError/TestSuccess/Fingerprint*/RePair*/ThemeSystem) |
| `test/`(+24) | desktop platform 12 + services 3 + di 1 + 页面 8 |

## 迁移方法

与 T-95 同法的 node 脚本(desktop 映射表:platform→platform/desktop、页面→features 子树)+ 三轮修正(目录级 package: 映射、文件级三条、双前缀 platform/desktop/desktop)。

## 测试

- **806/806 全绿**(T-95 的 503 + desktop 24 文件 303 用例)
- `flutter analyze` **error 0**(warning 为 master 既有)
- l10n:12 同名键保留 mobile 文案决策记录在案

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T97-1 | desktop 14 平台实现落位且互相引用解析 | ✅ |
| AC-T97-2 | desktop_providers 合流(10 provider 可用) | ✅ |
| AC-T97-3 | desktop 三页面落位编译 | ✅ |
| AC-T99-1 | l10n 双键系并入(194+140) | ✅ |
| AC-T99-2 | 同名键语义 diff 决策落档 | ✅ |
| AC-公共 | 806/806 + analyze 0 | ✅ |

## 移交

- desktop settings 子树(页面/providers/测试)T-102 与 mobile settings 合流时重迁(两边 provider 体系不同:autostart/连接测试仅桌面)。
- main.dart 的 desktopPlatformOverrides 接线在 T-103(WindowIntent 总线)一并落地。
