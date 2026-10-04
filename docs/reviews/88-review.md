# Review — Issue #48

T-48 小程序工程脚手架 · 分支 `feature/88` · merge → `releases/20261003/1.2` · Issue #48

## 任务

T-48 微信小程序客户端工程落地(小程序切片客户端侧首任务):原生 TS 工程(无 Taro)+ LAN TCP 分帧层 + vitest 测试基线。

## 变更清单

| 文件 | 变更 |
|------|------|
| `apps/qcopy_miniprogram/project.config.json` | 小程序工程配置(libVersion 2.18.0 = createTCPSocket 最低版;miniprogramRoot;node_modules/tests/dist 打包排除) |
| `miniprogram/app.json/.ts/.wxss` + `sitemap.json` | 入口与 5 页面注册(pair/home/list/send/upload,T-50~54 充实);Clay Trust 轻量子集样式 |
| `miniprogram/utils/net/frame_buffer.ts` | `FrameBuffer` 增量分帧器(4B 大端长度;4MB 上限先拒绝后分配;零长帧协议错误)+ `encode_frame` |
| `miniprogram/utils/net/tcp.ts` | `LanSocket`:wx.createTCPSocket Promise 封装;onMessage 喂 FrameBuffer → 每帧一次 onFrame;帧错误即断连 |
| `miniprogram/utils/codec/base64.ts` | 手写 std-alphabet base64(runtime/测试一致,不依赖已废弃的 wx.arrayBufferToBase64) |
| `package.json/tsconfig.json` | tweetnacl-ts(T-49 用)、miniprogram-api-typings、vitest、typescript |
| `tests/frame.test.ts` | 8 用例 |
| `.gitignore` | + mini program node_modules/dist |

## 踩坑

1. **ByteCursor 滑窗 bug**:shift 已消费 chunk 时未减 `length`,`available` 虚高 → take 越界读 undefined——被"逐字节喂入"测试当场抓出,修复后 8/8 绿。
2. TCPSocket.write 单参数无 fail 回调(typings 确认),发送失败经 onClose 呈现。

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T48-1 | 分帧器对齐 hub frame.rs 语义(roundtrip/多帧边界/任意分块/零长/超帧) | vitest 8/8(与 hub 测试同构) | ✅ |
| AC-T48-2 | `tsc --noEmit` 零错误(strict) | 本地验证 | ✅ |
| AC-T48-3 | 工程可被微信开发者工具导入(project.config + 5 页面骨架) | 文件齐备;真机导入 T-50 验证 | ✅(代码层) |
| AC-T48-4 | 零回归(monorepo 其余未触碰) | git 范围仅新增目录 | ✅ |

## 结论

打回次数 0;小程序工程与协议传输底座就绪,T-49 直接复用 FrameBuffer/LanSocket/base64。
