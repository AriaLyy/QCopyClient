# Review — Issue #44

T-44 自启动注册表 · 分支 `feature/44` · merge → `releases/20261003/1.2` · Issue #44

## 任务

T-44 登录自启 Windows 适配(D-F05)。`WindowsAutostartService implements AutostartService`(隐式接口,settings 层/provider 零类型改动),持久化到 `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`。

## 变更清单

| 文件 | 变更 |
|------|------|
| `lib/platform/windows_autostart.dart` | 新增:`RegistryStore` 抽象(镜像 LaunchAgentStore 形状)+ `Win32RegistryStore`(advapi32 FFI:RegOpenKeyEx/QueryValueEx/SetValueEx/DeleteValue,REG_SZ,NUL 结尾处理)+ `WindowsAutostartService`(enable 写 exe 路径 / disable 幂等 / isEnabled 查值;AutostartException 复用) |
| `lib/di/platform_providers.dart` | `autostartProvider` 按 `kHostIsWindows` 分派 |
| `test/platform/windows_autostart_test.dart` | 新增 7 测试(见 AC) |

## 技术要点

- **隐式接口复用**:`implements AutostartService` 而非抽公共接口——消费方(settings_providers)与 provider 静态类型零改动,两平台行为合同一致。
- **踩坑**:RegQueryValueEx 的 `lpcbData` 是 in/out 参数,入参必须预置缓冲区容量(1024),否则返回 ERROR_MORE_DATA 被误判为无值——已由真实注册表往返测试锁定。
- **幂等语义**:delete 对值不存在/键不存在均 no-op(与 LaunchAgent 删除一致);双调 disable 测试覆盖。
- **无提权**:HKCU 每用户,无需管理员。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T44-1 | enable→isEnabled true→disable→false,幂等;写入值为 exe 路径 | lifecycle 3 测试(in-memory store) | ✅ |
| AC-T44-2 | store 读/写/删异常包装为 AutostartException | error wrapping 2 测试 | ✅ |
| AC-T44-3 | Run 键路径与值名常量正确 | constants 测试 | ✅ |
| AC-T44-4 | **真实 HKCU 往返**(探针值自清理,不触真实值) | Windows 宿主 flutter test advapi32 直调 | ✅ |
| AC-T44-5 | 全量零回归 | desktop `flutter test` **330 passed**;analyze error 0 | ✅ |

## 结论

打回次数 0;自启动 Windows 通路打通且经真实注册表验证。真机登录启动行为留 T-47。
