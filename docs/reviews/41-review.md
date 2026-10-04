# Review — Issue #41

T-41 剪贴板 Win32 FFI · 分支 `feature/41` · merge → `releases/20261003/1.2` · Issue #41

## 任务

T-41 Windows 剪贴板监听(D-F01,US-T01 复制即同步的采集端)。`WinPasteboardBackend implements PasteboardBackend` 直接 FFI user32/kernel32,**零 MethodChannel、零 C++ runner 代码**;`PollingClipboard` 轮询逻辑零改动。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/win_pasteboard_backend.dart` | 新增:`GetClipboardSequenceNumber`(changeCount)/ CF_UNICODETEXT 读写 / 注册 "PNG" 格式优先 + CF_DIB 重编码(BI_RGB/BI_BITFIELDS 24/32bpp,top-down 与 bottom-up)/ CF_HDROP DROPFILES 首路径;OpenClipboard 占用重试 10×10ms |
| `lib/di/platform_providers.dart` | `clipboardProvider` 按 `kHostIsWindows` 分派:Windows → `WinPasteboardBackend`,macOS → `MethodChannelPasteboardBackend`(现装现用,非 TODO) |
| `pubspec.yaml` | + `win32 ^5.10.1` / `ffi` / `image ^4.x` |
| `test/platform/win_pasteboard_backend_test.dart` | 新增 5 测试(见下) |

## 技术要点

- **changeCount 语义对齐**:`GetClipboardSequenceNumber()` 可不开剪贴板读取,轮询零成本,与 NSPasteboard.changeCount 契约 1:1。
- **image 输出 PNG**(mime `image/png` 匹配 ClipboardWatcher 常量):先探测注册格式 "PNG"(浏览器/Office 附带),无则 CF_DIB 手动解头→逐像素→`image` 包 encodePng。
- **SetClipboardData 所有权转移**:成功后不 GlobalFree;失败路径释放,无泄漏。
- **同 WaitingContainer 无锁**:backend 全静态无状态,与 macOS 侧一致由 `PollingClipboard` 串行驱动。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T41-1 | 32bpp BI_RGB DIB→PNG 正确还原(含 bottom-up 行序) | `dibToPng` 单测:2x2 四色 decodePng 逐像素断言 | ✅ |
| AC-T41-2 | top-down(负高)DIB 行序保持 | 手工构造负高 1x2 断言 | ✅ |
| AC-T41-3 | 压缩/截断 DIB 返回 null(按"无图"处理) | 截断/越界用例 | ✅ |
| AC-T41-4 | **真实 Win32 往返**:writeText(含中文)→ text 读回一致 + sequenceNumber 递增 | Windows 宿主 flutter test 内直接 FFI 执行 | ✅ |
| AC-T41-5 | 文本剪贴板下 filePath 为 null | 负向用例 | ✅ |
| AC-T41-6 | 全量零回归 | desktop `flutter test` **314 passed**(309 + 5);analyze error 0 | ✅ |

## 局限

- CF_DIB 仅支持无压缩 24/32bpp;PNG/JPEG 压缩剪贴板格式(罕见)按"无图"跳过,与 macOS 读优先级一致不报错。
- 文件列表多选仅取首路径(CF_HDROP 首项)——与 macOS filePath 语义一致,多文件是后续迭代项。

## 结论

打回次数 0;Windows 剪贴板采集通路打通且经真实 OS 验证,D-F01 Win 实现完成。
