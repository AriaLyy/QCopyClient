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
