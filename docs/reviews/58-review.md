# Review Report — T-36 (#58)

- **PR**: #71 `[T-36] 设置页：中枢/指纹与信任/通知权限/外观主题/语言/关于 (#58)`
- **分支**: feature/58 → releases/20260818/1.1（squash）
- **merge_commit**: `37b5c4ddc2d8ac7723473c9c0cbda55251172b93`
- **engineer_commits**: `020463b`（AC-1 中枢分组）→ `e400de1`（AC-2 指纹与信任）→ `42352dd`（sync-merge b56274f）→ `1dd9cb8`（AC-3 通知分组）→ `3009b89`（AC-4 外观/语言/关于）→ `2ce91bc`（AC-5 指纹不符横幅）
- **日期**: 2026-08-25 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 359/359 独立复跑全绿；逐组 AC-T36-1..5 = 10+10+3+4+5（13 provider 级 + 19 widget 级）；异常全落测（无效输入不探测、探测失败原因、权限读取失败按未开启安全默认、无会话时横幅容错不崩溃、reduce-motion Duration.zero、其他事件不误抬横幅） |
| B | PRD 完善度 | 9/10 | 六分组全交付且即时生效无保存按钮；PM 决议③ 设置侧通知入口；A8 主题三选 200ms 过渡；US-T08 AC7 指纹不符警告横幅 + 重新配对入口；「尚未配对」态 |
| C | 技术方案一致 | 9/10 | SettingsNotifier 循桌面 AsyncNotifier 模式（updateHostPort/testConnection/repairPairing 接口逐行复核）；isValidHostPort 复用 T-32 单一真源未重复域规则；仅消费 T-27/T-32/T-34 交付面；内核/desktop 0 diff；ARB 131=131；模块外 1 文件（app.dart themeMode 迁移）必要且明示 |
| D | 打回次数 | 10/10 | 首次评审通过（429 中断为外部事件，两段工作均落盘存活） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 359/359 All tests passed（release 基线 327 + 新增 32） |
| 逐 AC 复跑 | AC-T36-1: 10/10 · -2: 10/10 · -3: 3/3 · -4: 4/4 · -5: 5/5 |
| commit 血统 | `git merge-base --is-ancestor b56274f HEAD` → true（sync-merge 42352dd 在链） |
| 范围红线 | `git diff b56274f..HEAD -- packages/ apps/qcopy_desktop` → 0 行 |
| 接口复核 | settings_providers.dart:188 updateHostPort / :204 testConnection / :225 repairPairing |
| 迁移复核 | app.dart:31 show-import themeModeProvider（settings 模块）+ :61 watch |
| ARB parity | python3 json：zh 131 = en 131 键集相等（+36/-1 每语言，含 T-33 带入 2 键） |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## sync-merge 冲突解决记录

两次：e7eab45（fast-forward 无冲突）；b56274f（42352dd 自动合并，T-33 的 2 个 ARB 键落点不同区域自动并集，gen-l10n 重生成 131/131 奇偶，合并后全量 359/359 验证）。

## AC 验收（Issue #58）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 5 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T36-1 | ✅ | 10/10 校验矩阵 + 探测三态 + 红框/SnackBar |
| AC-T36-2 | ✅ | 10/10 两态回显/复制/对话框导航/repair 清信任 |
| AC-T36-3 | ✅ | 3/3 权限两态 + 去开启刷新 |
| AC-T36-4 | ✅ | 4/4 主题 200ms + reduce-motion + 语言即时刷新 |
| AC-T36-5 | ✅ | 5/5 mismatch 抬旗 + 横幅 + danger 入口 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #58）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. `connectionTesterProvider` 生产探针占位（返回 failure 'Not configured'）——真实 TCP/HTTP 延迟探测待与 `syncSessionConfigProvider` 同批接线（T-37 集成收尾）
2. `kSettingsAppVersion = '1.0.0'` 手动同步 pubspec——build-time 注入待构建脚本演进
3. 「去开启」复用 requestPermission()（T-34 既有决策）——系统设置页深链需 app_settings 插件，T-37 决策
4. fingerprintMismatch 横幅对会话接线占位双层容错——接线落地后可移除（T-37）
5. 主题/语言 chips「随系统」文案两组重复（产品文案如此）——section 作用域 finder 消歧已落测试
6. reduce-motion 走 MediaQuery.disableAnimationsOf（仓库既有约定，假设接受）
7. 权限读取失败按未开启渲染（安全默认，假设接受）

## 结论

**T-36 交付合格。余量：T-31(#59) 续作中（再次 429，已恢复）、T-35(#60) 等 T-31、T-37(#61) 收官。**
