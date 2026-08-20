# Review Report — T-28 (#52)

- **PR**: #65 `[T-28] MobileSyncSession：WS + AUTH + 状态机 + 心跳 + 重连 + 队列 drain (#52)`
- **分支**: feature/52 → releases/20260818/1.1（squash）
- **merge_commit**: `2a6ebd90f300cd3790ee022512a39f69f51504ed`
- **engineer_commits**: `e263bbc`（T-28 实现）+ `c02c1c2`（sync-merge cb40f86，无冲突）
- **日期**: 2026-08-20 · **reviewer**: orchestrator（独立复跑核验，非采信工程师报告）

## CODE_REVIEW 评分（4 维度，≥36/40 门控）

| 维度 | 名称 | 得分 | 依据 |
|------|------|------|------|
| A | 单元测试覆盖 | 9/10 | 107/107 独立复跑全绿；逐组复跑 AC-T28-1..5 = 2+4+1+4+6 全绿 + heartbeat 2 + DI 3；异常场景充分（指纹不匹配拒连、三源吊销收敛、STREAM_CLOSED 死亡重入队、QUOTA 防毒化、空队列、REST streak 复位语义） |
| B | PRD 完善度 | 9/10 | US-T02/T03 连接与同步核心链路全交付；状态流订阅补发快照供 UI；BR-T06/T07/T08 逐条落地 |
| C | 技术方案一致 | 9/10 | 复用内核 AuthHandshaker/Ed25519Signer/WebSocketTransport/OfflineQueue（import 证据）；期望值由 spec 独立推导不调内核代码；diff 纯新增 4 文件 +1821 内核/desktop 零改动；TODO(CS-3) :450 规范标注；DI 占位边界清晰待 T-32/T-36 |
| D | 打回次数 | 10/10 | 首次评审通过（429 中断 ×2 为外部事件，非质量打回） |
| **合计** | | **37/40** | **≥36 → 通过，MERGE** |

## 独立核验证据

| 命令 | 结果 |
|------|------|
| `flutter analyze`（worktree 复跑） | No issues found! (0 issue) |
| `flutter test`（worktree 复跑） | 107/107 All tests passed（含 T-27 的 25 个） |
| 逐 AC 组复跑 | AC-T28-1: 2/2 · AC-T28-2: 4/4 · AC-T28-3: 1/1 · AC-T28-4: 4/4 · AC-T28-5: 6/6 |
| diff 范围 vs release tip | 4 新文件 +1821：sync_session.dart(547) / sync_providers.dart(116) / sync_session_test.dart(938) / sync_providers_test.dart(220) |
| 调试产物 | test/dbg_test.dart 已删除（ls 不存在） |
| 内核复用 | sync_session.dart / sync_providers.dart 均 `import 'package:qcopy_sync/...'` |
| CS-3 标注 | `TODO(CS-3)` sync_session.dart:450（reason 枚举全集待 hub 实测，未臆造字段） |
| 工程师自跑基线 | qcopy_sync 312/312 · qcopy_desktop 306/306 不回退 |

## AC 验收（Issue #52）

**AC 5/5 全部 [x]，证据逐条写入 Issue 正文并读回确认（读回 5 个 `[x]`）。**

| AC | 结论 | 关键证据 |
|----|------|----------|
| AC-T28-1 | ✅ | 2/2：fake Transport 端到端 connect→challenge→sign→AUTH_OK→push→ACK（30s 时效由内核 AuthHandshaker 承担） |
| AC-T28-2 | ✅ | 4/4：三态序列 + 退避 spec 独立推导 + 5min 慢速 + 复位判定 |
| AC-T28-3 | ✅ | 1/1：篡改指纹拒连 + 事件 |
| AC-T28-4 | ✅ | 4/4：三源收敛 SessionRevoked；UI 导航接线归启动任务；真机清单（CS-3 核对）归 T-37 |
| AC-T28-5 | ✅ | 6/6：升序 drain + cursor 回放 + 死亡重入队 + 防毒化 |

Issue 状态：**closed**（验收通过后显式关闭；PR 使用 Refs #52 未触发自动关闭）。

## 打回记录

无（首次通过；429 限额中断 ×2，恢复后继续）。

## 遗留与移交

1. **测试基建发现（重要，跨任务影响）**：内核 StreamIterator + 广播流的 AUTH 应答链有一跳调度仅真实事件循环可驱动（fakeAsync flushMicrotasks 无法完成 AUTH_OK 消费，已最小复现）。已用"真异步 + 微缩协作者"绕过；后续任务若需 fakeAsync 完整 AUTH，建议内核提供可注入流分发或 StreamQueue——**建议列入下迭代内核改进清单**
2. KICKED reason 枚举全集待 hub 实测（CS-3）；当前任何 KICKED 路由 needsPairing 并带原始 reason
3. DI 三占位（syncSessionConfig/fingerprintStore/syncLocalStore 抛 UnimplementedError）→ T-32（配对持久化 + 启动接线）与 T-36（设置页配置）
4. 指纹首次持久化属 T-32 配对流程；本任务只在持久化值存在时强校验
5. `secondsToNextRetry` 无逐秒倒计时 tick（UI 需要时再加，YAGNI）
6. **批次 4 解锁**：T-27+T-28 均已合并 → T-29/T-30/T-33/T-34/T-36 可调度（T-32 进行中）

## 结论

**T-28 交付合格。批次 3 剩 T-32（#53）进行中；批次 4 已解锁。**
