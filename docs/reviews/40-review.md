# Review — Issue #40

T-40 Keychain Windows/DPAPI · 分支 `feature/40` · merge → `releases/20261003/1.2` · Issue #40

## 任务

T-40 私钥安全存储 Windows 适配(D-F10 / 鉴权PRD BR-P05:私钥存 OS 安全存储)。`SecureStorageKeychainBackend` 从 macOS 专属扩展为双平台:macOS Keychain(accountName + first_unlock)不变;Windows 走 `WindowsOptions`(DPAPI 每用户加密)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/keychain_backend.dart` | 构造器加 `@visibleForTesting isWindows` seam;新增 `macOsOptions` / `windowsOptions` 字段(按 host 二选一);read/write/delete 同时转发 m/w options(插件按运行平台选择);`defaultMacOsOptions` 提为 `@visibleForTesting` 静态常量;文档中性化 |
| `lib/platform/secure_keystore.dart` | 仅 docstring 中性化(macOS Keychain → OS secure store,标注双平台) |
| `test/platform/keychain_backend_test.dart` | 新增 4 测试:Windows 臂(mOptions null + wOptions 生效)、macOS 臂(accountName=qcopy.qcopy_desktop)、三操作全转发 options、默认构造异或不变量 |
| `lib/di/platform_providers.dart` | 无代码改动(keychainBackendProvider 工厂路径已天然按平台) |

## 技术要点

- flutter_secure_storage 9.2.4 的 `Options` 基类不在主包公共 API(是 platform_interface 的 part),故采用「双侧 options 同传、插件按平台选择」模式,类型全部落在公共 API(`MacOsOptions` / `WindowsOptions`)内。
- Windows 侧无 accountName/accessibility 概念(DPAPI 按用户加密文件),`const WindowsOptions()` 即默认;`useBackwardCompatibility` 保持 false(密钥名不含受限字符)。
- 与 macOS 同 key 命名空间(`device_private_key` 等),跨平台首次运行各自生成密钥,互不影响。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T40-1 | Windows 臂走 DPAPI options | `keychain_backend_test.dart`:`isWindows: true` → wOptions 生效、mOptions null | ✅ |
| AC-T40-2 | macOS 行为零变化 | `isWindows: false` → accountName/accessibility 与 T-04 一致;secure_keystore 11 测试全绿 | ✅ |
| AC-T40-3 | read/write/delete 全转发 options | CapturingStorage 三操作断言 | ✅ |
| AC-T40-4 | 全量零回归 | desktop `flutter test` **309 passed**(306 + 4 新 - 1 合并计数);analyze error 0 | ✅ |

## 结论

打回次数 0;私钥存储 Windows 通路打通,真实 DPAPI 读写待 T-47 集成冒烟(需 release 构建 + 已配对环境)。
