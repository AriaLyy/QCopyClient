# Review — Issue #45

T-45 系统通知 Windows · 分支 `feature/45` · merge → `releases/20261003/1.2` · Issue #45

## 任务

T-45 接收通知 Windows 适配(US-T06 / BR-T03)。`LocalNotifierBackend implements NotificationBackend` 基于 `local_notifier` 插件(Windows Toast),`DesktopNotification` 通知逻辑(storageKey → 点击深链)零改动复用。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/local_notifier_backend.dart` | 新增:id 自增分配(`qcopy-<n>` identifier)/ `onClick` VoidCallback → int-id `activations` 流桥接(DesktopNotification 据此映射 storageKey 深链)/ cancelAll 逐个 close 容错 / requestAuthorization 恒 true(Windows 无 Flutter 可达的授权 API)/ 注入式 factory 测试 seam |
| `lib/di/platform_providers.dart` | `notificationProvider` 按 `kHostIsWindows` 分派 local_notifier / MethodChannel |
| `lib/main.dart` | 启动段 `localNotifier.setup(appName: 'QCopy')`(仅 Windows,guard 容错) |
| `pubspec.yaml` | + `local_notifier ^0.1.6`(注:首次 pub add 误入 workspace 根 pubspec,本 PR 修正移入 app) |
| `test/platform/local_notifier_backend_test.dart` | 新增 5 测试 + mock `local_notifier` channel(断言型 binding 下实例化 LocalNotification 需要) |

## 技术要点

- **零原生代码**:local_notifier 是纯插件(Toast 经 AUMID/快捷方式);未打包 exe 的 Toast 展示依赖开始菜单快捷方式存在,T-47 MSIX 打包兜底。
- **storageKey 语义保持**:showNotification 的 storageKey 参数透传给 DesktopNotification 的 id→storageKey 表,点击深链(file 懒下载跳转)逻辑与 macOS 完全一致。
- **踩坑**:LocalNotification 构造触发 LocalNotifier.instance 单例的 MethodChannel handler 注册,测试 binding 断言失败 → setUpAll mock channel。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T45-1 | requestAuthorization 恒 true | 测试 | ✅ |
| AC-T45-2 | showNotification id 自增、identifier 规范、show 调用 | 测试 | ✅ |
| AC-T45-3 | 点击桥接 activations 流携带分配 id | onClick 模拟 + pumpEventQueue | ✅ |
| AC-T45-4 | cancelAll 全关 + 已消失容错 | 2 测试(含抛错 toast) | ✅ |
| AC-T45-5 | 全量零回归 | desktop `flutter test` **335 passed**;analyze error 0 | ✅ |
| AC-T45-6 | 真机 Toast 弹出 | 移交 T-47(flutter run 冒烟) | ⏭ |

## 结论

打回次数 0;Windows 通知通路打通,真机 Toast 留 T-47。
