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
./run.sh <platform> [mode]     # 或 run.bat <platform> [mode]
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
| 剪贴板出站监听 | Win32 FFI | 占位(原生臂待补) | —(前台即读) |
| 托盘/热键/自启 | ✅ | ✅ | — |
| 通知 | local_notifier | 占位 | flutter_local_notifications |
| 扫码/分享接收 | — | — | ✅ |
| LAN 直连 | ✅(WSS/REST + LAN TCP 计划) | 同 | 同 |
