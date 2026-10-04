# Review — Issue #43

T-43 托盘 Windows · 分支 `feature/43` · merge → `releases/20261003/1.2` · Issue #43

## 任务

T-43 系统托盘 Windows 适配(D-F04,US-T11 连接状态指示)。`WindowsTray implements TrayInterface` 复用 `StatusItemTray` 的状态/脉冲架构,落地 Windows 交互惯例(UI 设计 §4.2)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/windows_tray.dart` | 新增:NotifyIcon 适配器。非模板 PNG(isTemplate:false);**双击唤起**——插件无原生双击事件,Dart 侧 500ms 两次 left-up 判定折叠为一次 `open_popup` action 分发(复用 TrayController 菜单通道,零接口变更);右键 mouse-up 显式 `popUpContextMenu()`(Windows 按需弹出);左键单击保持惰性(留 flyout) |
| `assets/icons/win/*.png`(11 个) | 新增:32px 非 PNG 模板图标——base(品牌底图)+ 五状态点(online 绿/reconnecting 黄 6 帧脉冲/offline 红 50% 透明底/pairing 靛/paused 斜杠),由 qcopy_mobile launcher icon 经 image 包脚本合成 |
| `pubspec.yaml` | assets 声明 `assets/icons/win/` |
| `lib/di/platform_providers.dart` | `trayProvider` 按 `kHostIsWindows` 分派 WindowsTray/StatusItemTray |
| `test/platform/windows_tray_test.dart` | 新增 6 测试 |
| `test/di/platform_providers_test.dart` | tray 断言平台感知(Windows→WindowsTray / macOS→StatusItemTray) |

## 技术要点

- **双击→菜单 action 复用**:`TrayInterface` 无图标激活回调;双击直接分发 `TrayMenuAction.openPopup`,TrayController 无需感知平台。三连击折叠为一次 summon(测试覆盖)。
- **脉冲帧**:复用 6 帧 200ms/帧骨架,帧图为黄色圆点半径 4→8→4 预渲染(模拟 scale 脉冲)。
- **时钟注入**:双击判定用可注入 `DateTime Function()`,fake clock 确定性测试。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T43-1 | 窗口 500ms 内两次单击 → 恰一次 open_popup;>500ms 不触发;三击折叠一次 | windows_tray_test 4 用例(injected clock) | ✅ |
| AC-T43-2 | 菜单点击走同一 action 通道(`__status__` 例外) | menu bridge 测试 | ✅ |
| AC-T43-3 | 五状态图标全覆盖且位于 win/ 资产目录,脉冲 6 帧 | state icon table 测试 + 资产目检 | ✅ |
| AC-T43-4 | 全量零回归 | desktop `flutter test` **323 passed**(317 + 6);analyze error 0 | ✅ |
| AC-T43-5 | 真机托盘可见/双击唤起 | 移交 T-47(flutter run 冒烟) | ⏭ |

## 结论

打回次数 0;托盘 Windows 实现完成,真实 NotifyIcon 渲染待 T-47 集成冒烟。
