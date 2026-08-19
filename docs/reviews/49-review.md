# Review Report — T-25 (#49)

- **PR**: #62 `[T-25] qcopy_mobile 脚手架 + melos + l10n + 主题 + DI 骨架 (#49)`
- **分支**: feature/49 → releases/20260818/1.1（squash）
- **merge_commit**: `ef03d1839bbdec42906c47c6850e8458894f9bf6`
- **engineer_commit**: `68dcf0d87f10fdce88a274d8b35ce83190eaa46b`
- **日期**: 2026-08-18 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 28/28 独立复跑全绿；5 测试文件逐一映射 5 条 AC（DI override ×5、主题令牌 ×11、路由 smoke ×5、引导门 ×4、l10n ×3）；iOS 7 seam 抛错回归标记；真机项正确归 T-37 |
| B | PRD 完善度 | 9/10 | §5 i18n（zh/en 30 键对齐、硬编码 0）、Clay Trust 双主题 + 移动密度令牌、五路由 + 引导门、Android 10+（minSdk 29）全交付；业务功能按拆分归后续任务无遗漏 |
| C | 技术方案一致 | 9/10 | §1.1 分层/文件落位一致；7 seam Provider 与 interfaces 清单一致；iOS 显式 `UnimplementedError('iOS: 下迭代')`（grep 10 处）；melos test:flutter 双 app 扩容（melos 6 非交互兼容）；qcopy_sync 零改动 |
| D | 打回次数 | 10/10 | 首次评审通过，0 打回 |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 28/28 All tests passed |
| `melos bootstrap`（worktree 复跑） | SUCCESS "3 packages bootstrapped"（工程师 ×2 + 编排器 ×1 幂等） |
| grep 硬编码（presentation+theme，排除 _tokens.dart） | `Color(0x` / `fontSize:` 命中 0 |
| ARB JSON 解析 | zh 30 键 = en 30 键，键集相等 |
| `melos run test` / `test:flutter`（工程师跑，分支无内核/desktop 改动） | qcopy_sync 312/312 · qcopy_desktop 306/306 基线不回退 |

## PRD / 技术方案对照

- PRD §5（i18n zh/en、主题、兼容 Android 10+）→ AC-T25-3/4 ✅
- PRD §7.4（monorepo path 依赖复用内核）→ AC-T25-1 ✅（内核零改动，git diff 仅 melos.yaml + 纯新增 app）
- 技术方案 §1.1 分层 / §2 平台 seam / §3 domain seams → AC-T25-5 ✅
- UI 设计 §1.2 移动令牌（type-scale-m / touch-target 48dp / status-strip 36dp 等）→ AC-T25-3 ✅
- UI 设计 §2.1 路由与引导门 → AC-T25-2 ✅

## AC 验收（Issue #49）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T25-1 | ✅ | analyze 0；bootstrap ×3 幂等；path 依赖编译（测试 import 内核接口） |
| AC-T25-2 | ✅ | routes_smoke ×5 + 页内导航；startup_gate 两分支 + loading + error |
| AC-T25-3 | ✅ | 令牌 11 用例；grep 硬编码 0 |
| AC-T25-4 | ✅ | gen-l10n 3 文件；zh/en 30=30；getter 编译期缺键失败 |
| AC-T25-5 | ✅ | 7 seam override fake 通过；iOS 抛错 ×10 处 |

Issue 状态：**closed**（PR "Closes #49" 随合并自动关闭；验收核验于关闭后完成，5/5 通过维持 closed）。

## 打回记录

无（首次通过）。

## 遗留与移交

1. `needsPairingProvider` 默认 true（简化实现，TODO 标注）→ T-26（Keystore）+ T-32（指纹存储）接线真实 `PairDeviceUseCase.needsPairing()`。
2. Android 分支 7 seam 占位 throw（按任务边界）→ T-26/27/29/32/33 替换真实实现并替换对应回归标记测试。
3. `melos run analyze`（全仓 dart analyze）在基线 13ec5da 即有既有 warning（qcopy_sync 3 条 / desktop 多条）→ 非本 PR 引入；AC-T37-3 收尾时统一处置。
4. worktree 需在 packages/qcopy_sync 跑一次 `dart run build_runner build`（gitignored 产物）→ 已纳入后续工程师派单指令。
5. 后续 PR 改用 `Refs #N`（避免 Gitea 在验收前自动关闭 Issue，验收通过后显式 Close）。

## 结论

**T-25 交付合格，进入批次 2（T-26 #50 + T-27 #51）。**
