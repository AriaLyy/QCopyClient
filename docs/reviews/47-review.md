# Review — Issue #47

T-47 集成冒烟 + 打包 · 分支 `feature/47` · merge → `releases/20261003/1.2` · Issue #47

## 任务

T-47 Windows 切片收尾:release 构建全链路冒烟 + 版本对齐。

## 变更清单

| 文件 | 变更 |
|------|------|
| `apps/qcopy_desktop/pubspec.yaml` | `version: 1.0.0+1 → 1.2.0+20261003`(对齐 release 分支 `releases/20261003/1.2`,命名沿用 v1.1 的 `x.y.z+日期` 惯例) |

## 冒烟结果(Windows 11 + VS Community 2022)

| 项 | 结果 |
|----|------|
| `flutter build windows --release` | ✅ 74s(全新)→ 12s(增量),产物 `build\windows\x64\runner\Release\qcopy_desktop.exe` |
| Release 进程启动存活 | ✅ 启动后 6s 进程在(88MB RSS,含 Flutter 引擎),`taskkill` 正常回收 |
| 版本资源注入 | ✅ FileVersion/ProductVersion = `1.2.0+20261003`,ProductName = `QCopy`(T-38 Runner.rc 宏链路生效) |
| 内核全量测试 | ✅ `melos run test:dart` SUCCESS |
| desktop 全量测试 | ✅ `flutter test` **336 passed** |

### 单元级真实 OS 冒烟(已随各任务落地)

| 通路 | 任务 | 方式 |
|------|------|------|
| Win32 剪贴板写读 + 序号递增 | T-41 | flutter test 内 user32 FFI 直调(含中文) |
| HKCU Run 键 REG_SZ 往返 | T-44 | advapi32 FFI 探针(自清理) |

### 待人工真机项(需 UI 会话/中枢环境,移交用户验收)

托盘 NotifyIcon 渲染与双击唤起、Ctrl+K 全局热键、Toast 弹出(未打包 exe 依赖开始菜单快捷方式)、bonsoir mDNS 发现中枢、与 macOS 端端到端配对同步。清单对齐 UI §4/§5/§6 与需求探索共识 §6 NFR。

## MSIX 打包评估(结论:暂缓)

- 现状:release exe(zip 分发)已可用;`msix` pub 包可一键打包,需配置签名证书(PFX/自签 + 信任安装)。
- MSIX 的增益:Toast 稳定性(AUMID 内置)、卸载干净、Store 分发可能。
- 决策:**本切片不引入**,作为后续可选项(配置模板见 msix 文档,`msix_config:` 加 pubspec 即可)。若真机 Toast 受限于 unpackaged 限制再启动。

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T47-1 | release 构建通过且版本资源对齐 | ✅ |
| AC-T47-2 | 产物进程启动存活 | ✅ |
| AC-T47-3 | 全量测试零回归(内核 + desktop 336) | ✅ |
| AC-T47-4 | MSIX 评估结论落档 | ✅(暂缓,理由如上) |

## 结论

打回次数 0;Windows 切片(T-38~T-47)代码面完成,进入真机人工验收阶段。
