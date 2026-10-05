# Review — Issue #106

T-106 旧目录删除与收尾 · 分支 `feature/106` · merge → `releases/20261003/1.2` · Issue #106

## 任务

T-106 单 app 合并收官:删除 `apps/qcopy_desktop` 与 `apps/qcopy_mobile`(57,340 行,git 历史可溯),Windows 产物改名 `qcopy_app.exe`,melos scope 与 README 更新。

## 变更清单

| 项 | 变更 |
|----|------|
| 删除 | apps/qcopy_desktop(26 lib+test 文件)/ apps/qcopy_mobile(121 文件)——全部内容已迁入 qcopy_app(T-95~T-104) |
| `windows/CMakeLists.txt` + `Runner.rc` | project/BINARY_NAME/版本资源 → qcopy_app |
| `melos.yaml` | test:flutter scope → qcopy_app |
| `apps/qcopy_app/README.md` | 新增:结构/构建矩阵(含 JDK 17~21 要求)/平台能力表 |

## 验证

- `melos bootstrap`:2 包(qcopy_app + qcopy_sync)SUCCESS
- `melos run test:flutter`:SUCCESS(qcopy_app 806 用例)
- `flutter analyze` error 0

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T106-1 | 旧目录删除,无残留引用 | ✅(grep 干净) |
| AC-T106-2 | Windows 产物名 qcopy_app.exe | ✅ |
| AC-T106-3 | melos/README/工作区收敛 | ✅ |

## 结论

打回次数 0;**单 Flutter app 多平台结构落地完成**——一套代码覆盖 Windows/macOS/Android,遗留项:桌面出站监听(session 件共享)、macOS 原生臂、真机联调。
