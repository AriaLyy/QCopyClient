# Review — Issue #42

T-42 mDNS/热键 Windows 冒烟 · 分支 `feature/42` · merge → `releases/20261003/1.2` · Issue #42

## 任务

T-42 全局快捷键 Windows 化(D-F02)+ mDNS/bonsoir Windows 支持确认(D-F11 前置)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/hotkey_accelerator.dart` | 新增:`popupHotkeyAccelerator`(Windows `ctrl+k` / macOS `cmd+k`)与 `settingsHotkeyAccelerator`(`ctrl+comma` / `cmd+comma`),按宿主平台选择 |
| `test/platform/hotkey_accelerator_test.dart` | 新增 3 测试:平台选择、`normalizeAccelerator` 防降级(`ctrl` 不得被改写,防 Windows 退化成 MOD_WIN)、settings 快捷键 |

## 技术要点

- `GlobalHotkey._parse` 已支持 `ctrl` → `HotKeyModifier.control`(hotkey_manager Windows 实现 = MOD_CONTROL);`meta/cmd` 在 Windows 上映射 MOD_WIN,故平台选择器在源头规避。
- 热键的生产注册接线(常驻编排调 `popupHotkeyAccelerator`)属后续常驻任务;T-21 交付的能力层 + 本任务的 accelerator 选择器组合后零额外改动。
- **mDNS/bonsoir**:5.1.11 声明 Windows 支持(系统 mDNS)。`flutter test` 无法跑 platform channel,真机发现冒烟(`_qcopy._tcp.local` 列表)移至 **T-47 集成冒烟**(需 release 构建 + 中枢在线)。风险预案:无 Bonjour/mDNS 服务环境时文档要求安装 Bonjour Print Services 或评估 nsd_planB。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T42-1 | Windows 选 ctrl+k / macOS 选 cmd+k | hotkey_accelerator_test 平台分支断言 | ✅ |
| AC-T42-2 | `ctrl+k` 过 normalizeAccelerator 不被改写(防 MOD_WIN) | `'ctrl+k'→'ctrl+k'`,`'meta+k'→'cmd+k'` | ✅ |
| AC-T42-3 | 全量零回归 | desktop `flutter test` **317 passed**;analyze error 0 | ✅ |
| AC-T42-4 | bonsoir Windows 冒烟 | 移交 T-47(review 风险栏已记录) | ⏭ |

## 结论

打回次数 0;热键 Windows 化在源头(accelerator 选择器)完成,mDNS 真机冒烟移交 T-47。
