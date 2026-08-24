# Review Report — T-33 (#56)

- **PR**: #70 `[T-33] BonsoirMdns 实现 + 手输页「发现的中枢」列表 (#56)`
- **分支**: feature/56 → releases/20260818/1.1（squash）
- **merge_commit**: `8da94e0e1d087e8f3f53722f66998d6cbbecb3a2`
- **engineer_commits**: `7f09424`（BonsoirMdns NSD 适配器 + DiscoveryRepository 接入，AC-T33-1）→ `3384aaf`（手输页发现区 + 点选预填，AC-T33-2）
- **日期**: 2026-08-24 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 327/327 独立复跑全绿；逐组 AC-T33-1/2/3 = 7+2+2；异常全落测（超时/空/后端错误→空从不抛异常、多网卡 server_id 去重、畸形 TXT/非法端口过滤、空发现折叠保持手输唯一路径）；真机 NSD 按设计归 T-37 |
| B | PRD 完善度 | 9/10 | US-T08 AC1 mDNS 发现交付：主机名+IP 列表、无发现/超时空列表走手输、不新增顶级页面；点选预填复用 T-32 setHostPort；4 项假设全部明示 |
| C | 技术方案一致 | 9/10 | 复用内核 DiscoveryRepository（移动仅注入实现，循桌面 MacosMdns 同构模式）；import 方向 grep 复核 mobile → qcopy_sync、单一 `_qcopy._tcp` 常量；内核/desktop 0 diff；ARB zh 96 = en 96；T-32 手输页仅增量扩展（校验/导航逻辑零改动） |
| D | 打回次数 | 10/10 | 首次评审通过（sync-merge e7eab45 为 fast-forward 无冲突） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 327/327 All tests passed（release 基线 315 + 新增 12） |
| 逐 AC 复跑 | AC-T33-1: 7/7 · AC-T33-2: 2/2 · AC-T33-3: 2/2（按 `--name` 子串匹配的实测组计数；工程师报 6/4/2 为按文件分布口径，两组口径合计一致，无缺失） |
| commit 血统 | `git merge-base --is-ancestor e7eab45 HEAD` → true（sync-merge fast-forward） |
| 范围红线 | `git diff e7eab45..HEAD --stat -- packages/ apps/qcopy_desktop` → 0 行 |
| import 方向 | bonsoir_mdns.dart:20 `package:qcopy_sync/qcopy_sync.dart`；`_qcopy._tcp` 单一常量 4 处引用 |
| ARB parity | python3 json：zh 96 = en 96 键集相等 |
| 依赖钉版 | pubspec `bonsoir: ^5.1.11`（与桌面同版，注释记录兼容性） |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## AC 验收（Issue #56）

**AC 3/3 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 3 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T33-1 | ✅ | 7/7 三分支 + 去重/畸形过滤/错误不抛；真机 NSD 归 T-37 |
| AC-T33-2 | ✅ | 2/2 顶部发现区 + 点选预填；空/超时折叠 |
| AC-T33-3 | ✅ | 2/2 + grep 复核 import 方向与零重定义；analyze 0 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #56）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. `MdnsDiscoveryRepository` 暂置移动 data 层（内核桥接为 T-13 遗留、内核本任务禁改）——内核演进时上提为内核实现
2. 真机 NSD（NsdManager 实际响应、多网卡实测）归 T-37 真机清单
3. 空发现完全折叠 section（无「未发现」占位文案）——手输表单即 fallback（工程师假设 2，验收接受，T-37 真机可复核）
4. 进入手输页自动发现一次（内核默认 5s）+ 离页 autoDispose——刷新交互（下拉重扫）未做，如需归 T-35/T-37 决策
5. `pubspec.lock` 仓库约定 gitignore——CI 重新解析 `bonsoir ^5.1.11`
6. 观察项（未处理）：`platform_providers.dart` 中 `filePickerProvider` 的 "TODO(T-33)" 注释编号疑似另一任务编号——已在 T-35 范围跟踪
7. 4 个既有测试固件加 fake mdnsProvider 覆盖（断言未动）——防真实 bonsoir 通道 5s pending timer

## 结论

**T-33 交付合格。余量：T-31(#59) 续作中、T-36(#58) 续作中、T-35(#60) 等 T-31、T-37(#61) 收官。**
