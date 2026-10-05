# Review — Issue #105

T-105 三端构建验证 · 分支 `feature/105` · merge → `releases/20261003/1.2` · Issue #105

## 构建结果(qcopy_app @ feature/105)

| 目标 | 结果 | 备注 |
|------|------|------|
| `flutter build windows --debug` | ✅ 74.2s | 产物 `qcopy_desktop.exe`(runner 名遗留,T-106 改) |
| `flutter build apk --debug` | ✅ 3m01s | **需 JDK 17~21**——本机默认 Java 25(class major 69)被 Gradle 拒;`-Dorg.gradle.java.home=<JDK21>` 后成功。已记录构建要求 |
| `flutter build macos` | ⏭ 移交 | 本机无 macOS;宿主目录自 desktop 原样,风险低 |
| 依赖并集 | ✅ | desktop 专属插件(win32/ffi/local_notifier/tray/hotkey/window_manager)与 mobile 专属(mobile_scanner/flutter_local_notifications/receive_sharing_intent/sqflite)在三端构建互不破坏,「条件臂」策略成立 |

## 结论

合并后单 app 三端可构建(2/3 本机验证,1 项移交);Windows exe 改名随 T-106。
