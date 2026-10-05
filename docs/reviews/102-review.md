# Review — Issue #102

T-102 settings 合流 · 分支 `feature/102` · merge → `releases/20261003/1.2` · Issue #102

## 任务

T-102 设置页合流:mobile 六 section 为基座,desktop 独有的**自启动开关**以平台自适应 section 插入(Win/macOS 显示,Android 隐藏)。desktop settings 页其余功能(host:port+测试连接、指纹警示、主题)mobile 版已覆盖,不重复迁移;ConnectionStatusBar 由 mobile `connection_status_strip` 承担。

## 变更清单

| 文件 | 变更 |
|------|------|
| `features/settings/widgets/autostart_section.dart` | 新增:桌面专属开关,接 `autostartProvider`(kHostIsWindows→WindowsAutostartService/LaunchAgent),enable 传 `Platform.resolvedExecutable`;异常回滚开关态 |
| `features/settings/settings_page.dart` | ListView 按 `Platform.isWindows || isMacOS` 插入 AutostartSection(About 之后) |

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T102-1 | 桌面显示自启开关且可切换(LaunchAgent/注册表) ✅(代码层) |
| AC-T102-2 | Android 不显示该 section ✅ |
| AC-T102-3 | 全量 806/806 + analyze 0 ✅ |

## 结论

打回次数 0;settings 合流完成,真机自启行为随 T-105 验证。
