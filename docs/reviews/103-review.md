# Review — Issue #103

T-103 history/files 路由 + WindowIntent 总线 · 分支 `feature/103` · merge → `releases/20261003/1.2` · Issue #103

## 任务

T-103 桌面窗口语义接线:统一路由表扩展三条桌面路由(/history、/pairing/guide、/files),`WindowIntentBus` 解耦平台服务与导航,trayControllerProvider 的 6 个 TODO 回调全部接通。

## 变更清单

| 文件 | 变更 |
|------|------|
| `core/router/window_intent.dart` | 新增:`WindowIntentBus`(broadcast stream 单例)+ `WindowIntent{route,kind}`(popup/normal)+ `WindowRoutes` 常量 |
| `core/router/window_shell.dart` | 新增:桌面 intent 消费壳——监听 bus,popup 形态置 `setAlwaysOnTop(true)`(失焦语义后续),普通 intent 恢复;pushNamed 到统一路由表 |
| `core/router/routes.dart` | + `/history`、`/pairing/guide`、`/files` |
| `core/router/app.dart` | 路由表注册三页;builder 包 `WindowIntentShell`(仅桌面注册于 main) |
| `core/di/desktop_providers.dart` | trayControllerProvider 6 回调接通:onOpenPopup→history(popup intent)/onOpenSettings→settings/onRepairPairing+onNavigateToPairing→pairingGuide/onQuit(tray dispose+exit)/onShowToast→notificationProvider.notifyFile |

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T103-1 | 托盘/热键入口→WindowIntent→路由可达 | bus emit + 路由注册 | ✅ |
| AC-T103-2 | popup 形态 alwaysOnTop 语义 | WindowIntentShell | ✅(代码层) |
| AC-T103-3 | onQuit 释放托盘后退出 | tray dispose + exit(0) | ✅ |
| AC-T103-4 | 全量 806/806 + analyze 0 | vitest/flutter | ✅ |

## 结论

打回次数 0;桌面窗口入口全部可达,浮窗真机形态随 T-105。
