# A2A 协议 v2：Flutter 架构师 → Flutter 工程师

## 目标

确保「技术方案 → 工程实施」交接结构化、可校验、可追溯。

## 版本

- 当前：`flutter_tdd_a2a/v2`
- 兼容：仅新增可选字段；新增/改必填字段必须升主版本。

## 时序图

```plantuml
@startuml
title Flutter TDD A2A 交接
actor User as 用户
participant PM as "产品经理"
participant UI as "UI 设计师"
participant Arch as "架构师"
participant Orch as "编排器"
participant TE as "测试工程师"
participant FE as "工程师"

用户 -> Orch : 需求
Orch -> PM : 启动产品阶段
PM -> Orch : PRD
Orch -> UI : 启动 UI 阶段
UI -> Orch : UI 设计
Orch -> Arch : 启动架构阶段
Arch -> Orch : 技术方案 + A2A 载荷
Orch -> Orch : A2A 校验
Orch -> TE : 启动 RED 阶段
TE -> Orch : 测试文件
Orch -> FE : 转发 A2A + 测试
FE -> FE : 校验范围与约束
FE -> Orch : ACK(accepted/rejected)
Orch -> TE : 启动 VERIFY 阶段
TE -> Orch : 测试报告
Orch -> 用户 : 结论与下一步
@enduml
```

## 消息结构（必填）

```json
{
  "proto": "flutter_tdd_a2a/v2",
  "from": "arch",
  "to": "eng",
  "hid": "<uuid>",
  "ts": "<ISO8601>",
  "tech": {
    "title": "<方案标题>",
    "prd_sum": "<PRD 摘要>",
    "ui_sum": "<UI 摘要>",
    "api": "<API 端点 + 请求/响应 Schema>",
    "arch": {
      "domain": "<Entity + Repository 接口 + UseCase>",
      "data": "<Repository 实现 + API 数据源 + Model>",
      "presentation": "<Page + ViewModel(Riverpod Notifier) + Widget>"
    },
    "err": "<错误处理策略>",
    "diagrams": "<PlantUML 架构图代码块（组件图 + 时序图 + 部署图）>"
  },
  "scope": {
    "platform": "flutter",
    "features": ["<功能点>"],
    "non_goals": ["<不做>"]
  },
  "constraints": [
    "TDD：先测试再实现",
    "Clean Architecture + Riverpod",
    "flutter-mandatory-rules 全部 14 条",
    "代码注释英文",
    "Material 3 + 响应式"
  ],
  "tests": {
    "accept": ["<验收标准>"],
    "scenarios": ["<测试场景映射>"]
  },
  "open": ["<待确认>"]
}
```

## 字段映射（v1 → v2）

| v1 字段 | v2 字段 | 说明 |
|---------|---------|------|
| `protocol` | `proto` | 协议标识 |
| `handoff_id` | `hid` | 交接 ID |
| `timestamp` | `ts` | 时间戳 |
| `tech_solution` | `tech` | 技术方案 |
| `tech_solution.prd_summary` | `tech.prd_sum` | PRD 摘要 |
| `tech_solution.ui_design_summary` | `tech.ui_sum` | UI 摘要 |
| `tech_solution.api_contracts` | `tech.api` | API 契约 |
| `tech_solution.flutter_architecture` | `tech.arch` | 架构 |
| `tech_solution.error_handling_strategy` | `tech.err` | 错误策略 |
| `tech_solution.diagrams` | `tech.diagrams` | PlantUML 架构图 |
| `test_mapping` | `tests` | 测试映射 |
| `test_mapping.acceptance_criteria` | `tests.accept` | 验收标准 |
| `test_mapping.test_scenarios` | `tests.scenarios` | 测试场景 |
| `open_questions` | `open` | 待确认 |

## 扩展字段（可选）

- `del.paths`：期望代码路径（原 `deliverables.expected_code_paths`）
- `del.tests`：必跑测试路径（原 `deliverables.required_tests`）
- `risk`：风险标识（原 `risk_flags`）

## 校验规则

- `proto` 必须 `flutter_tdd_a2a/v2`
- `from` = `arch`，`to` = `eng`
- `hid` 全局唯一，UUID
- `ts` ISO8601
- `tech.api` 必须含端点、请求、响应 Schema
- `tech.arch` 必须含 domain/data/presentation 三层
- `tech.diagrams` 必须含至少 1 张 PlantUML 组件图（@startuml...@enduml）
- `scope.features` 至少 1 项
- `constraints` 至少 1 项
- `tests.accept` 至少 1 项
- `open` 必须存在，可空数组

## ACK 回执

```json
{
  "proto": "flutter_tdd_a2a/v2",
  "hid": "<uuid>",
  "rcv": "eng",
  "status": "accepted|rejected",
  "code": "OK|BAD_PAYLOAD|NO_CONTRACT|SCOPE_MISS|NO_DESIGN",
  "msg": "<说明>",
  "ts": "<ISO8601>"
}
```

## 门控

- `accepted` → 进入工程实现。
- `rejected` → 禁止实现，回退架构师修复重发。

## 失败场景

| 场景 | code | 处理 |
|------|------|------|
| 字段缺失 | `BAD_PAYLOAD` | 补齐重发 |
| API 契约不完整 | `NO_CONTRACT` | 补端点/Schema 重发 |
| 范围不一致 | `SCOPE_MISS` | 确认重发 |
| 缺 UI 设计 | `NO_DESIGN` | 补设计重发 |

## 重试策略

- 最多 3 次。
- 每次修复上次失败原因。
- 超限升级用户决策。
