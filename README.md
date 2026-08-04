# QCopyClient

QCopy 终端（Flutter）monorepo。本仓库承载 **qcopy_sync 共享同步内核**（纯 Dart package）+ **桌面端 / 移动端 app**，通过 path 依赖在 monorepo 内复用内核。

> 本次迭代（v1.0）首切片：`qcopy_sync` 内核 + macOS 桌面端端到端闭环。Windows 桌面、Android、iOS 为后续切片。

## 工程结构

```
QCopyClient/
├── melos.yaml                  # monorepo 工作区编排（bootstrap / scripts）
├── pubspec.yaml                # workspace 根（name: qcopy_client_workspace，非发布）
├── README.md
├── packages/
│   └── qcopy_sync/             # 跨端共享同步内核（纯 Dart package，零宿主框架依赖）
│       ├── lib/qcopy_sync.dart # barrel export —— app 仅 import 此文件
│       ├── test/               # 单测 / 契约往返
│       └── pubspec.yaml        # riverpod / web_socket_channel / dio / cryptography / meta
└── apps/
    └── qcopy_desktop/          # macOS 桌面 Flutter app（path 依赖 qcopy_sync）
        ├── lib/                # 入口 + 平台实现 + 桌面常驻编排
        ├── test/
        ├── macos/              # macOS 原生工程（Info.plist / entitlements）
        └── pubspec.yaml        # qcopy_sync: path: ../../packages/qcopy_sync
```

## qcopy_sync — 共享同步内核

- **纯 Dart package**：`pubspec.yaml` 不含任何宿主框架依赖，可在所有端（桌面/移动）复用。
- **平台能力解耦**：内核定义 abstract interface（剪贴板 / KeyStore / mDNS / 通知 / 日志），由各 app 注入平台实现（DIP）。内核零宿主依赖。
- **公开入口**：`lib/qcopy_sync.dart` 是唯一 barrel export。**消费者只允许 `import 'package:qcopy_sync/qcopy_sync.dart'`，禁止直接 import 内部路径**。
- 后续 task（T-02 ~ T-15）逐步在 barrel 中 export：协议编解码 / Transport / AUTH 握手 / LWW 合并 + cursor 回放 / sha256 / 去重 / 大文件分流 / 重连退避 + 心跳 / 离线队列 / 本地持久化 / mDNS + QR / SPAKE2 配对。

## qcopy_desktop — macOS 桌面 app

- 通过 path 依赖引用内核：`qcopy_sync: path: ../../packages/qcopy_sync`。
- 当前为 T-01 骨架（最小入口 + 可跑通的空测试）。主题令牌 / l10n / window_manager / 平台 DI 在 T-16 落地。

## 快速开始

环境：Flutter 3.27.x / Dart 3.6.x / [melos](https://pub.dev/packages/melos)（全局安装）。

### 一次性引导（安装依赖并链接本地包）

```bash
melos bootstrap
```

### 跑测试

```bash
# 内核（纯 Dart）
cd packages/qcopy_sync && dart pub get && dart test
# 或：melos run test:dart

# 桌面 app（Flutter）
cd apps/qcopy_desktop && flutter pub get && flutter test
# 或：melos run test:flutter
```

### 静态分析

```bash
melos run analyze
```

## 约束

- **只搭骨架（T-01）**：本任务不实现编解码 / transport / auth 等逻辑（YAGNI），仅建立 monorepo 结构、barrel、path 依赖、空测试可跑通。功能由后续 task 增量交付。
- **内核零宿主依赖**：`grep -i flutter packages/qcopy_sync/pubspec.yaml` 应无命中。

## 平台依赖选型

|能力（qcopy_sync interface）|macOS 实现（apps/qcopy_desktop）|选型理由|
| ------------------------------| -----------------------------------------| ----------------------------------------------|
|mDNS 发现（`MdnsInterface`）|`MacosMdns` —— Bonjour 查询 `_qcopy._tcp.local`|采用 [`bonsoir`](https://pub.dev/packages/bonsoir) ^5.1：单一跨平台 Flutter 插件（macOS/iOS/Android）、活跃维护，免去本 app 手写原生 Bonjour 代码。Windows / 移动端后续复用同一 `MdnsInterface` 注入各自后端。|

> `MacosMdns` 通过可注入的 `BonjourBrowser` seam 隔离 `bonsoir` 平台通道：生产由 `BonsoirBonjourBrowser` 包装插件，单测注入 fake browser，无需真实平台通道。
## ed25519 密钥管理（T-04 / M-P06）

终端的唯一长期凭证是本地 ed25519 私钥（终端PRD BR-T05 / 鉴权PRD BR-P05）。密钥管理分两层：

- **接口层（qcopy_sync）**：`KeyStoreInterface`（`platform/keystore_interface.dart`）定义纯 Dart 契约——`generateKeyPair()` / `sign(challenge)` / `getPublicKey()`；私钥永不导出、不入库、不进日志。领域层 `KeyStoreRepository`（`domain/repositories/`）复用同一契约供 UseCase 依赖（DIP）。
- **macOS 实现（qcopy_desktop）**：`MacosKeystore` 实现上述契约，ed25519 算法用 `cryptography` 包；私钥种子经 `flutter_secure_storage` 存入 macOS Keychain（accountName=`qcopy.qcopy_desktop`，accessibility=`first_unlock`）。私钥损坏/缺失 → 抛 `KeyUnavailableException`（US-T08：跳配对引导）。

### Keychain 存取方式选型

当前选用 `flutter_secure_storage`（macOS Keychain 后端），理由：无需编写原生 Swift、跨平台一致 API。`MacosKeystore` 通过抽象 `KeychainBackend` 解耦存储后端，单测注入内存 double 即可全逻辑验证。

**Secure Enclave 路线图**（未来增强）：当前私钥种子经 Keychain 加密落盘，硬件隔离级别为 Keychain 数据保护类。真正的 Secure Enclave 私钥生成（私钥永不离 SEP）需要原生 method channel（Swift 调 `SecKeyCreateRandomKey` + `kSecAttrTokenIDSecureEnclave`），届时替换 `SecureStorageKeychainBackend` 即可，`MacosKeystore` 逻辑零改动（DIP）。

### 跑密钥管理测试

```bash
# qcopy_sync 接口契约（纯 Dart）
cd packages/qcopy_sync && dart test test/platform/keystore_interface_test.dart

# macOS Keychain 实现（Flutter，注入内存 KeychainBackend）
cd apps/qcopy_desktop && flutter test test/platform/macos_keystore_test.dart
```

