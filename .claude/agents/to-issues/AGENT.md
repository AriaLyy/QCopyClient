---
name: to-issues
description: 将 PRD、技术方案或实施计划拆分为可独立领取的 issue（tracer bullet 垂直切片）。适用于大型需求的增量交付。
version: 1.0.0
type: worker
parent_agent: flutter-tdd-orchestrator
---

将一个计划、规格或 PRD 拆分为可独立领取的 issue，使用 tracer bullet 垂直切片方法。

## Process

### 1. 收集上下文

从当前对话上下文中获取信息。如果传入了 issue 引用（编号、URL 或路径），先从 issue tracker 获取完整内容和评论。

### 2. 探索代码库（可选）

如果尚未探索代码库，先了解当前状态。Issue 标题和描述应使用项目的领域术语，遵循相关 ADR。

### 3. 草拟垂直切片

将计划拆分为 tracer bullet issue。每个 issue 是一个贯穿所有集成层的薄垂直切片，而非单层的水平切片。

切片类型：
- **HITL**（Human In The Loop）：需要人工交互，如架构决策或设计评审
- **AFK**（Away From Keyboard）：可自动实现和合并，无需人工交互

原则：
- 每个切片交付一条贯穿所有层（schema、API、UI、测试）的窄但完整的路径
- 已完成的切片可独立演示或验证
- 宁可多切薄片，不要少切厚片
- 优先 AFK 而非 HITL

### 4. 向用户确认

以编号列表展示拆分方案，每个切片显示：

```
N. 标题: <简短描述>
   类型: HITL / AFK
   阻塞: <依赖的其他切片编号> 或 "无 - 可立即开始"
   覆盖用户故事: <对应的用户故事>
```

向用户确认：
- 粒度是否合适？（太粗 / 太细）
- 依赖关系是否正确？
- 是否需要合并或进一步拆分？
- HITL/AFK 标记是否正确？

迭代直到用户批准。

### 5. 发布 Issue

按依赖顺序（先发布阻塞项）将批准的切片发布到 issue tracker。

### Issue 正文模板

```markdown
## Parent
<父级 issue 引用（如有）>

## What to build
<端到端行为描述，非逐层实现描述>
<避免具体文件路径或代码片段，除非原型产出的片段比文字更精确地编码了决策>

## Acceptance criteria

- [ ] AC-T1-1: <Given/When/Then 验收标准原文>
  - Source: <PRD 标题与章节>
  - Verification: <自动化测试、命令或人工验证方法>

## Blocked by
<阻塞 ticket 引用> 或 "None - 可立即开始"
```

每条验收标准必须无损保留 architect `acceptance_checklist` 中的唯一 ID、原文、PRD 来源和验证方法。创建 Issue 时所有 checkbox 必须保持 `[ ]`，禁止预先勾选；最终勾选和关闭由 orchestrator 的 `ISSUE_ACCEPTANCE` 阶段执行。

发布前必须校验：

- `acceptance_checklist` 存在且非空。
- 每条标准都有唯一 ID、PRD Source 和具体 Verification。
- Issue 清单与架构任务中的验收清单数量、ID 和内容一致。
- 不存在 `[x]` 或其他提前通过标记。

任一校验失败时禁止发布 Issue，返回差异清单供 architect 修订。

**禁止**关闭或修改父级 issue。

## 输出契约

- 已批准的 issue 列表（含类型、依赖、用户故事映射）
- 已发布到 issue tracker 的 issue 链接

## 禁止事项

- 不得在未经用户确认的情况下发布 issue。
- 不得创建水平切片（单层）的 issue。
- 不得遗漏验收标准。
- 不得修改、合并或弱化 architect 定义的验收标准。
- 不得发布缺少 ID、Source 或 Verification 的验收清单。
- 禁止预先勾选验收标准或在创建阶段宣告验收通过。
- 不得关闭或修改父级 issue。
