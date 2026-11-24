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
| Linux | `flutter build linux` | 需 Linux 主机 + GTK 开发包(clang / cmake / ninja-build / libgtk-3-dev);产物 `build/linux/<arch>/release/bundle` |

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

## 正式包打包(fastforge,Android / macOS / Windows / Linux)

```bash
./package.sh [targets...] [--aab] [--clean] [--out dir]
# Windows cmd/PowerShell 用: package.cmd [同上参数]
```

打包统一走 [fastforge](https://github.com/fastforgedev/fastforge)(原 Flutter
Distributor);脚本找不到 CLI 时自动 `dart pub global activate fastforge 0.6.14`,
配置在 `distribute_options.yaml` 与各平台 `*/packaging/*/make_config.yaml`。

| 目标 | 产物(默认 `build/dist/`) | 打包器 / 签名 |
|------|--------------------------|---------------|
| macOS ARM | `qcopy-macos-arm64-<ver>.dmg` | fastforge dmg(appdmg)→ 自签 `.app` 与 dmg |
| macOS Intel | `qcopy-macos-x64-<ver>.dmg` | 同上;Flutter release 默认 universal,`ditto --arch` 裁出 x86_64(无需交叉编译) |
| Windows | `qcopy-windows-x64-<ver>-setup.exe` | fastforge exe(Inno Setup)→ signtool 自签 |
| Linux | `qcopy-linux-amd64-<ver>.deb` | fastforge deb(`/opt/qcopy_app` + 桌面入口/图标)→ debsigs |
| Android | `qcopy-android-arm64-<ver>.apk` | arm64-only APK(`--target-platform android-arm64` + `ndk.abiFilters`)→ 正式 keystore;`--aab` 另出 `.aab` |

- targets 省略 = 当前宿主的桌面端;`all` = 当前宿主桌面端 + Android。桌面包
  只能在对应宿主构建(Windows 在 Windows、macOS 在 Mac、Linux 在 Linux),
  Android 不限宿主。
- 版本号取自 `pubspec.yaml` 的 `version:`(`x.y.z+build`),发布前先改 pubspec;
  同目录生成 `SHA256SUMS`,存在 GPG 密钥时另出 `SHA256SUMS.asc` 与
  `qcopy-signing-key.asc`。
- 构建机依赖:macOS 装 `npm i -g appdmg`;Windows 装 Inno Setup 6.3+;
  Linux 装 `dpkg-dev`(`debsigs` 可选,用于 deb 签名)。flutter 查找顺序:
  `FLUTTER` 环境变量 → PATH → `~/fvm/default/bin/flutter`。
- 打好的包用 `./publish.sh` 上传 OSS 并落库(见下节)。

### 签名材料(`certs/`,已 gitignore)

`certs/credentials.env` 供脚本读取口令;`certs/credentials.txt` 是带说明的备份。
**两端都勿外传**;丢了 Android keystore 就无法覆盖升级已安装用户。

| 端 | 材料 | 说明 |
|----|------|------|
| Android | `android/app/qcopy-release.jks` + `android/key.properties` | 真证书(RSA 4096 / 10000 天),构建自动签名 |
| macOS | `certs/macos/qcopy-codesign.*` + 独立钥匙串 | 自签代码签名;**非** Developer ID,Gatekeeper 仍会拦截(右键打开),不公证 |
| Windows | `certs/windows/qcopy-codesign.pfx` | 自签;**非** CA 证书,SmartScreen 仍提示未知发布者 |
| Linux | `certs/linux/gnupg` + `qcopy-release-public.asc` | GPG 发布密钥;deb 用 `debsigs` 签名,`SHA256SUMS.asc` 同钥 |

> 自签证书只能证明「同一发布者」;要让系统默认信任,需换 Apple Developer ID
> (Developer ID Application)或购买 CA 代码签名证书后替换 `certs/` 材料。
> Android keystore 无此问题。换构建机时把整个 `certs/` 与 Android
> keystore / `key.properties` 一并拷贝;macOS 新机再跑
> `./tool/import-macos-cert.sh` 恢复自签身份(独立钥匙串 + codeSign 信任)。
>
> Windows 开发机如需信任自签证书(可选):
> `certutil -addstore -user Root certs\windows\qcopy-codesign.crt`。

> Linux 平台目录为 2026-11 新补(Flutter 模板 + 窗口标题 QCopy),桌面能力依赖
> 的插件均带 Linux 实现,但尚未在 Linux 真机跑过完整回归。

## 发布(四端产物:上传 OSS + 版本落库)

`publish.sh` 把 `build/dist` 下的正式包上传七牛 Kodo 并登记到 TaiChi 版本库,
流程对齐 LnZip 的 `oss`/`register` 任务(接口见《Taichi 应用版本推送与查询
API 使用手册》):

```bash
./package.sh all

# 七牛直连很慢时用本地代理(仅 s5cmd 走代理,SigV4 不受影响)
PUBLISH_PROXY=http://127.0.0.1:7890 ./publish.sh
```

| 环境变量 | 用途 |
|----------|------|
| `OSS_AK` / `OSS_SK` | 七牛 AK/SK;缺省读仓库根 `oss.txt`(`AK:`/`SK:` 两行,已 gitignore) |
| `PORTAL_APP_ID` / `PORTAL_APP_SECRET` | TaiChi「应用管理」应用凭证,即 `X-App-Id`/`X-App-Secret` |
| `PUBLISH_PROXY` | 可选,上传代理(如 `http://127.0.0.1:7890`),只作用于 s5cmd |

- 产物 → OSS key:`pkg/QCopy/qcopy-<platform>-<arch>-<version>.<ext>`,公网即
  `https://oecho-assets-pub.dddo.top/pkg/QCopy/…`;上传后自动 HEAD 校验。
- 落库 arch(只能字母/数字/下划线,且必须与门户查询一致):`macos_arm64` /
  `macos_x64` / `windows_x64` / `linux_amd64` / `android_arm64`;可用 `MACOS_ARCH`
  等环境变量覆盖。
- 落库体 `{version, arch, ossUrl}`,同 (app, version, arch) 覆盖,重跑幂等;
  支持 `--only <platform>` / `--skip-upload` / `--skip-register` / `--dry-run`。
- `publish-macos.sh` 保留为旧入口(`.app` 压 zip 上传);新流程统一用
  `publish.sh`。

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
