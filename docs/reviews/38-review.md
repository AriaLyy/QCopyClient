# Review — Issue #38

T-38 Windows 构建打通 · 分支 `feature/38` · merge → `releases/20261003/1.2` · Issue #38

## 任务

T-38 Windows 构建打通(Windows 切片首任务)。范围:`flutter create --platforms=windows` 生成 `apps/qcopy_desktop/windows/` 平台目录,Runner.rc 元数据,QCopy 应用图标;**零 Dart 改动**,runner C++ 模板保持原样(不写 MethodChannel handler)。

对应需求探索共识 §2.3「紧随切片:Windows 桌面(D-F01~F06 的 Win 实现)」的工程前置;技术选型遵循已确认决策「Win32 FFI + pub 插件,不写 C++ 原生层」。

## 变更清单

| 文件 | 变更 |
|------|------|
| `apps/qcopy_desktop/windows/**` | 新增:`flutter create --platforms=windows` 生成的标准 runner 工程(CMakeLists / runner / flutter),模板未改 |
| `apps/qcopy_desktop/windows/runner/Runner.rc` | CompanyName/FileDescription/ProductName `com.example`/`qcopy_desktop` → `QCopy`;版本号经 `FLUTTER_VERSION_*` 宏对齐 pubspec 1.0.0 |
| `apps/qcopy_desktop/windows/runner/resources/app_icon.ico` | 替换为 QCopy 图标(自 qcopy_mobile `mipmap-xxxhdpi/ic_launcher.png` 生成,7 尺寸 16~256,BMP/DIB 条目——rc.exe 不支持 PNG 条目条目,见踩坑) |
| `apps/qcopy_desktop/.metadata` | 增加 `platform: windows` 迁移记录(手工,保留原 revision,避免本机 fork 哈希污染) |

## 验收(自定 AC,工程任务)

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T38-1 | `windows/` 平台目录生成,runner 模板零业务改动 | `git diff windows/runner/*.cpp` 为空(仅 Runner.rc 元数据) | ✅ |
| AC-T38-2 | `flutter build windows --debug` 通过 | `√ Built build\windows\x64\runner\Debug\qcopy_desktop.exe`(53.9s,VS Community 2022 17.14) | ✅ |
| AC-T38-3 | 版本资源对齐 pubspec | FILEVERSION 走 `FLUTTER_VERSION_MAJOR/MINOR/PATCH/BUILD` 宏(1.0.0+1) | ✅ |
| AC-T38-4 | 应用图标为 QCopy 品牌 | 7 尺寸 BMP 条目 ICO(372KB),资源编译通过(RC2176 修复后) | ✅ |
| AC-T38-5 | 零回归:`dart analyze` / 全量测试 | `melos run test:dart` SUCCESS;desktop `flutter test` **306 passed**(与 T-24 基线一致);analyze 仅 master 既有 24+3 条(unused import / style,非本任务引入) | ✅ |

## 踩坑记录

1. **rc.exe 不支持 PNG-compressed ICO 条目**(RC2176 "old DIB"):首版 ICO 用 PNG 条目(Vista+ 资源管理器可读)但 VS 资源编译器只认 BMP/DIB 条目 → 重写生成器输出 `BITMAPINFOHEADER + BGRA bottom-up + AND mask` 传统条目。
2. **`.metadata` 被本机 fork flutter 重写**:ohos fork 的 revision/channel 会覆盖原值 → 手工保留原 revision 仅追加 windows 条目。
3. 本机 Flutter 为 ohos fork(3.27.5),Windows 桌面工具链(Visual Studio 2022)可用,构建产物正常。

## 结论

打回次数 0;Windows 工程目录落库,Dart 层零改动零回归,后续 T-39+ 在此基线上分派平台实现。
