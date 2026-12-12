# 设置页重设计 · 验收清单（跨迭代存档，2026-12-12）

> 交付分支：`releases/20261212/1.5`（cfaf15b）｜评审明细：`docs/reviews/settings-2026-12-review.md`
> 流程：flutter-tdd-orchestration 五任务（T-1~T-5），issue 全部验收 [x] 后关闭。

## Issue → PR → 验收

| Issue | 任务 | PR | AC | 状态 |
|---|---|---|---|---|
| #160 | T-1 设置档位 token 与锚点条/分区组件 | #165 | 2/2 | closed |
| #161 | T-2 四分区 IA 装配与锚点导航 | #166 | 5/5 | closed |
| #162 | T-3 连接合并卡与冗余清理 | #167 | 5/5 | closed |
| #163 | T-4 偏好/桌面/关于与密度统一 | #168 | 5/5 | closed |
| #164 | T-5 规范修订与全量回归 | #169 | 2/2 | closed |

**AC 合计 19/19，全部有可追溯证据（测试名 + 实跑输出 + PR/commit）记录在各 issue 正文。**

## PRD 主验收标准（AC-1~16）落点

- AC-1/2/3/8/9/14 → T-2（settings_page_structure_test 8 条）
- AC-4/5/6/11/12 → T-3（connection_section_test 7 条）
- AC-7/10/13/15/16 → T-4（preferences_section_test 5 条）+ T-2/T-3 承接断言
- P0-8（规范修订）→ T-5（§11.3 重写 + 否决历史）

## 全量回归

- 最终 tip（cfaf15b 前身 00caedf + 文档）实跑 `flutter test --concurrency=5`：
  **1617 通过 / 0 失败 / 2 skipped**（基线 1489，净增 128 条门控测试）。

## 遗留（见评审报告遗留清单）

真机手感三项（spy/28 盒分段/状态带双按钮并排）+ 同步限制块行式统一 + 两个组件常量提升 token。
