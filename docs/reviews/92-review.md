# Review — Issue #52

T-52 剪贴板/文件列表页 · 分支 `feature/92` · merge → `releases/20261003/1.2` · Issue #52

## 任务

T-52 列表页:SYNC 游标拉取、搜索、点击复制、置顶/删除、file_large 分片下载(经 DOWNLOAD_FILE/FILE_CHUNK)。

## 变更清单

| 文件 | 变更 |
|------|------|
| `utils/protocol/sync_api.ts` | `sync_batch`(游标+limit)/`pin_record`/`delete_record`/`download_blob`(chunk 循环拼装)/`save_to_sandbox`(FileSystemManager) |
| `pages/list/*` | 游标合并去重(新→旧排序)、搜索过滤、行操作(复制/置顶/删除/下载)、广播触发自动刷新、未连接提示 |

## 验收

| AC | 内容 | 证据 | 结果 |
|----|------|------|------|
| AC-T52-1 | SYNC 拉取+游标去重合并 | refresh 实现;协议逻辑由 hub e2e 背书 | ✅ |
| AC-T52-2 | 搜索/复制/置顶/删除 | 行操作接线(session_manager.request) | ✅ |
| AC-T52-3 | file_large 分片下载→沙箱 | download_blob + save_to_sandbox | ✅ |
| AC-T52-4 | 全量 32/32 + tsc 零错误 | vitest/tsc | ✅ |

## 结论

打回次数 0;列表页闭环,真机验证随 T-54 联调。
