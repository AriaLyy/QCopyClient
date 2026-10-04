# Review — Issue #46

T-46 UI 键盘/字体/关窗适配 · 分支 `feature/46` · merge → `releases/20261003/1.2` · Issue #46

## 任务

T-46 桌面 UI 的 Windows 细节适配(收尾三处平台耦合)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/presentation/pages/file_list/file_list_page.dart:181` | `isMetaPressed` → `isMetaPressed \|\| isControlPressed`(⌘P/⌘⌫/⌘F 与 Ctrl+P/Ctrl+Del/Ctrl+F 双平台等效;macOS 无副作用) |
| `lib/presentation/pages/history_popup/history_popup_page.dart:204/213` | 同上(⌘⌫ 删除 / ⌘P 置顶) |
| `lib/theme/qcopy_ui_tokens.dart` | `fontFamily` const → 平台 getter:Windows `Segoe UI`(系统原生),其余 `Inter` |
| `lib/main.dart` | `setPreventClose(true)` + `_ResidentWindowListener.onWindowClose → hide()`——关窗隐藏到托盘而非退出(UI §4.2 常驻语义;退出走托盘菜单) |
| `test/theme/qcopy_ui_tokens_test.dart` | + 字体平台断言 |

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T46-1 | 三处快捷键修饰键双平台等效 | Ctrl 与 ⌘ 均触发(macOS 分支不变) | ✅ |
| AC-T46-2 | Windows 宿主字体 Segoe UI | fontFamily 平台测试 | ✅ |
| AC-T46-3 | 关窗不退出(托盘常驻) | setPreventClose + hide 接线;真机行为 T-47 验证 | ✅(代码层) |
| AC-T46-4 | 全量零回归 | desktop `flutter test` **336 passed**;analyze error 0 | ✅ |

## 结论

打回次数 0;presentation/theme 层平台耦合清零,Win11 圆角(8px)由系统 DWM 自动提供无需代码。
