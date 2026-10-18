# qcopy_app

QCopy 统一 Flutter 客户端——**一套代码,多平台**(Windows / macOS / Android)。

## 结构(Flutter 标准单工程)

```
lib/
├─ main.dart              # 入口:桌面做窗口/通知初始化
├─ core/
│  ├─ theme/              # Clay Trust 设计令牌(桌面+Compact 两套字号)
│  ├─ router/             # 统一路由表 + StartupGate + WindowIntentShell(桌面)
│  └─ di/                 # platform_providers(平台分派)+ desktop_providers(桌面专属)+ 移动组合根
├─ platform/
│  ├─ desktop/            # Windows/macOS 实现(FFI 剪贴板/托盘/热键/自启/通知)
│  ├─ mobile/             # Android 实现(扫码/分享接收/通知/Keystore/断点续传)
│  └─ shared/
├─ services/              # 出站监听/广播处理/托盘控制/会话/分享(全端共享)
├─ domain/                # seams + usecases(平台无关业务)
├─ features/              # pairing(扫码+桌面5步)/assistant/home/list/send/upload/settings/revoked
├─ presentation/shared/   # 共享组件(状态条/Toast/横幅/通知路由)
└─ l10n/                  # en/zh(双键系已合并)
```

## 构建

| 目标 | 命令 | 备注 |
|------|------|------|
| Windows | `flutter build windows` | |
| Android | `flutter build apk` | **需 JDK 17~21**(Gradle 拒绝 Java 25;`-Dorg.gradle.java.home=<jdk>` 或 JAVA_HOME) |
| macOS | `flutter build macos` | |

## 启动脚本

```bash
./run.sh <platform> [mode]     # cmd/PowerShell 用: run.cmd <platform> [mode]
```

| 示例 | 行为 |
|------|------|
| `./run.sh windows` | 桌面调试运行(flutter run,热重载) |
| `./run.sh windows release` | 构建 release exe 并启动 |
| `./run.sh android` | 构建调试 apk(JDK 自动探测)→ adb 安装 → 启动 |
| `./run.sh android release` | release apk 同上 |
| `./run.sh macos` | 需在 macOS 主机执行 |

## 平台能力

| 能力 | Windows | macOS | Android |
|------|---------|-------|---------|
| 剪贴板出站监听 | Win32 FFI | ⚠️ 剪贴板通道已实现，待 macOS 真机验证 | —(前台即读) |
| 托盘/热键/自启 | 托盘/热键 ✅（启动接线）· 自启 ✅（设置页） | 托盘/通知/自启未实现（启动降级，不崩溃） | — |
| 通知 | local_notifier | 未实现（无原生端，调用降级为日志） | flutter_local_notifications |
| 扫码/分享接收 | — | — | ✅ |
| LAN 直连 | ✅(WSS/REST + LAN TCP 计划) | 同 | 同 |

### macOS 待真机验证（T-17 剪贴板通道）

以下交付在 Windows 主机上编写，**未经 macOS 编译与运行**（Swift 侧标注
`UNVERIFIED-ON-MACOS`）。macOS 用户请在 Mac 上逐项验证：

1. 构建并运行：`cd apps/qcopy_app && flutter run -d macos`（首次先
   `flutter pub get`；若 Xcode 报 MacosPasteboardChannel.swift 未找到，检查
   `macos/Runner.xcodeproj` 是否包含该文件——已手动登记，无需 pod install）。
2. 启动日志预期：`boot` 行 `os=macos`；无 `MacosPasteboardBackend: channel
   "com.qcopy.desktop/pasteboard" failed ...` 报错（该行出现 = Swift 处理器
   未注册，剪贴板通道降级为空快照）。
3. 文本出站：在任意 App 复制一段文本，配对后的手机应收到该文本（观察日志
   `startup.outbound` 后无剪贴板报错）。
4. 文本入站：手机推送文本，Mac 系统剪贴板应变为该内容（⌘V 粘贴验证）。
5. 图片出站：截图（⇧⌘4 → 复制）或浏览器“复制图像”，手机应收到 PNG。
6. 文件出站：Finder 中复制一个文件，手机应收到该文件。
7. 无原生端的降级面：托盘/通知/自启在 macOS 未实现——启动不崩溃，仅日志
   记录 `startup.tray` / `startup.receive` 等降级错误行。
