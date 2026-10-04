# Review — Issue #54

T-54 聊天文件上传 · 分支 `feature/94` · merge → `releases/20261003/1.2` · Issue #54

## 任务

T-54 小程序切片收官任务:从微信聊天选文件 → 分片上传到中枢 → PUSH_CLIP 通知其它设备;实时广播流。

## 变更清单

| 文件 | 变更 |
|------|------|
| `utils/protocol/upload.ts` | `upload_file`:chooseMessageFile 路径读取 → 48KB 顺序分片(→64KB base64,契约 §2.3)→ UPLOAD_CHUNK(乱序即失败)→ eof 取 sha256 storage_key → PUSH_CLIP{file_large} |
| `pages/upload/*` | 选择/上传按钮(loading+进度)、mime 按扩展名推断、实时 BROADCAST_CLIP 流(近 20 条) |

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T54-1 | 聊天文件→分片上传→PUSH_CLIP(代码层) ✅ |
| AC-T54-2 | 广播实时更新列表 ✅ |
| AC-T54-3 | 全量 32/32 + tsc 零错误 ✅ |
| AC-T54-4 | 真机全链路联调 ⏭(见下) |

## 真机联调清单(切片收口,需 Android 微信 + hub 运行)

1. 桌面端/仪表板生成配对码 → 小程序配对(device-xxx 入 DeviceTrust)
2. 首页徽标转绿(AUTH_OK + PING)
3. 桌面复制文本 → 小程序列表 SYNC 出现 → 点击复制
4. 小程序选择聊天文件 → 上传 → 桌面端 BROADCAST 收到 file_large → 懒下载
5. 列表下载文件 → send 页转发给朋友(微信会话收到原文件)
6. iOS 微信:扫码路径配对(mDNS 区隐藏)

## 结论

打回次数 0;小程序切片 T-48~T-54 代码面全部落地,进入真机联调阶段。
