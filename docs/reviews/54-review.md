# Review Report — T-29 (#54)

- **PR**: #68 `[T-29] 分享接入 + ClipSendService：512KB 分流 + 进度反馈 + 可重试 (#54)`
- **分支**: feature/54 → releases/20260818/1.1（squash）
- **merge_commit**: `41ac91407c322e9d706863119fe76451017f1346`
- **engineer_commits**: `963b03a`（T-29 实现，24 文件 +2946/−12）+ `ea89d25`（sync-merge 8b9a7bd）
- **日期**: 2026-08-21 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 245/245 独立复跑全绿（合并树全量）；逐组 AC-T29-1..5 = 4+22+16+4+1；异常全落测（空/非文本丢弃、离线入队 DI 端到端、QUOTA_EXCEEDED 不入队 vs DUP_PUSH 良性、反馈中断隔离、重试防抖、批量跳过已交付） |
| B | PRD 完善度 | 9/10 | US-T01 全链路 + PM 决议① 前台/冷启动路由 + BR-T01 512KB 分流 + A2 立即发送 + AC-T29-5 host 秒表 <1s（真机 CS-4 归 T-37） |
| C | 技术方案一致 | 9/10 | 512KB 精确分流（+1 字节走上传带 storage_key）；T-28 文件仅使用未修改；Clean Architecture 落位（data adapter / domain usecase / services / presentation）；通知 ID 隔离设计（9000 起 vs T-34 notifyFile 1 起）；ARB 键并集 zh=en=67 相等 |
| D | 打回次数 | 10/10 | 首次评审通过（MERGEABLE=False 为 PR 就绪前 sync-merge 流程步骤，非质量打回） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑，合并树） | 245/245 All tests passed（基线 107 + T-29 53 + T-30 35 + T-34 50） |
| 逐 AC 复跑 | AC-T29-1: 4/4 · AC-T29-2: 22/22 · AC-T29-3: 16/16 · AC-T29-4: 4/4 · AC-T29-5: 1/1 |
| commit 血统 | `git merge-base --is-ancestor 963b03a HEAD` → true |
| Manifest | SEND/SEND_MULTIPLE grep 命中 2 处 |
| ARB parity | python3 json：zh 67 = en 67 键集相等 |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## sync-merge 冲突解决记录（8b9a7bd）

实际冲突仅 l10n 层 5 文件：ARB 键并集（share 8 键 + T-34 10 键 = 33 键/locale，值与 metadata 原样）→ `flutter gen-l10n` 重新生成；platform_providers_test / app.dart / pubspec.yaml git 自动合并并逐一人工核验。通知双通道共存验证：T-34 notifyFile（id 从 1）与 T-29 showProgress 系（id 从 9000）无冲突。

## AC 验收（Issue #54）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 5 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T29-1 | ✅ | 4/4 manifest 解析保护；真机分享列表归 T-37 |
| AC-T29-2 | ✅ | 22/22 sha256→DedupGuard→512KB 分流→PUSH |
| AC-T29-3 | ✅ | 16/16 SnackBar+冷启动通知双通道 |
| AC-T29-4 | ✅ | 4/4 拒绝可重试+防抖+批量跳过 |
| AC-T29-5 | ✅ | 1/1 host 秒表 <1s；真机 CS-4 归 T-37 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #54）。

## 打回记录

无（首次通过；sync-merge 属 PR 就绪流程）。

## 遗留与移交

1. 上传进度不确定：SendProgress.fraction 恒 null（内核 FileUploader 无进度 seam，本迭代只读）——下迭代内核改进
2. `shareFileHttpProvider` 占位（T-32/T-36 启动接线提供 host:port+dio）；>512KB 上传路径以 fakes 单测
3. 通知重试标签 T-27 默认 + 标签 DI 默认 zh（有 locale 感知 override 点）——与渠道名本地化一并推迟
4. `ShareEntryService.start()` 启动接线归 T-37（main/app 未动）
5. receive_sharing_intent 钉 ^1.8.1（1.9.0 需 Flutter ≥3.38 vs 工具链 3.27.5；升级需重审 media 流映射）
6. 不可读分享图片 → 失败+重试（静默跳过为备选，待产品确认——建议 T-37 真机阶段定夺）
7. **T-31(#59) 文件助手页解锁**（依赖 T-29 ✅ + T-25 ✅）——待 T-32 完成后与 T-33/T-36 一起调度或先行

## 结论

**T-29 交付合格。批次 4 剩 T-32(#53) 收尾中；T-31(#59) 已解锁可调度。**
