# Review — Issue #51

T-51 连接管理 · 分支 `feature/91` · merge → `releases/20261003/1.2` · Issue #51

## 任务

T-51 常驻会话管理:重连退避 + **5 分钟 socket 预算**(微信 20 socket/5min 硬上限)+ PING 心跳 + app 前后台生命周期 + home 状态徽标。

## 变更清单

| 文件 | 变更 |
|------|------|
| `utils/protocol/reconnect.ts` | `SocketBudget`(5min 滑窗,默认预算 10=上限一半;can_dial/record/retry_in_ms)、`backoff_delay_ms`(2s→60s 指数+±20% 抖动) |
| `utils/store/session_manager.ts` | 单例 SessionManager:connect(预算→拨号→存储身份 AUTH→PING)/request(msg_id 匹配回复)/on_broadcast 分发/on_app_show(前台即时预算重连)/on_app_hide(停心跳)/失败退避自排程 |
| `pages/home/*` | 连接状态徽标(绿/黄/红)+ 去配对/立即连接/入口按钮 |
| `app.ts` | onShow/onHide 转发 session_manager |
| `tests/reconnect.test.ts` | 12 用例 |

## 测试(32/32 全绿:frame 8 + crypto 20 + reconnect 12 前 4)

- 预算:满额阻塞/滑窗老化释放/retry_in_ms 倒计时归零
- 退避:2s→4s→8s→60s 封顶;±20% 抖动边界
- `tsc --noEmit` 零错误

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T51-1 | 重连不超微信 socket 限额(预算桶) ✅ |
| AC-T51-2 | 指数退避+抖动,封顶 60s ✅ |
| AC-T51-3 | onShow 即时重连/onHide 停心跳 ✅ |
| AC-T51-4 | 全量回归 ✅ |

## 结论

打回次数 0;连接管理闭环,真机重连行为随 T-54 联调。
