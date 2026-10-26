# QCopy 桌面 / 平板 UI 重设计决策记录（2026-10）

范围：QCopyClient 桌面端（Windows / macOS）与平板端（Android 平板）的界面重设计。本轮以交互式 HTML 预览逐版评审，共出 5 版，当前采纳方向为**方案 E（导航栏 + 页面 + Ctrl+K 唤起汇总面板）**。本文记录判定依据与规格，避免后续重走弯路。

## 1. 现状盘点（代码实测）

| 事实 | 证据 |
| --- | --- |
| 全 app 是一条扁平路由栈，没有侧栏 / 底部栏 / 抽屉，每个 surface 都是整窗页面 + AppBar | `core/router/app.dart:190-201` |
| 宽度断点只切主题密度，不切布局 | `app.dart:156-161`，断点 `kQCopyRegularBreakpoint=480`、`kQCopyWideBreakpoint=640`（`qcopy_style_profile.dart:38,41`） |
| `showsRail`（可放导航 rail）token 定义了但无人使用，桌面无持久导航 | `qcopy_style_profile.dart:143` |
| `bubbleMaxWidth=280` 定义在移动端 token 类却在所有平台无条件生效，最大化窗口里气泡仍 280px | `qcopy_ui_tokens.dart:570` → `qcopy_item_row.dart:444,468` |
| 手机交互原样上桌面：RefreshIndicator + SnackBar、Dismissible 滑动删除、+ 弹 modal bottom sheet | `assistant_page.dart:316-368`、`assistant_input_bar.dart` |
| 桌面默认窗仅 480×320；设置 720、配对向导 680 居中窄列；文件页单列 | `main.dart:33`、`settings_page.dart:114`、`pairing_guide_page.dart:151-155` |
| 桌面已有全局唤起小窗：380×480 always-on-top，Ctrl+K 唤起，↑↓/Enter/Esc 键盘操作，复制或失焦即隐藏 | `history_popup_page.dart:43-46`、`hotkey_accelerator.dart:16,20`、`main.dart:104-129` |
| 已有两套设计家族：`fluent`（阅读/操作面）与 `macos`（配置面），由宽度驱动行高、圆角、gutter、contentMaxWidth | `qcopy_style_profile.dart:32,45,146-187` |

## 2. 五版探索与判定

| 版 | 锚点 / 结构 | 判定 | 否决或采纳的原因 |
| --- | --- | --- | --- |
| A | 自由发挥的三栏工作台（侧栏 232 + 列表 382 + 预览） | 否：**太重** | 常驻侧栏 + 多栏 + 表格密度；且只有「读历史」，缺主动作 |
| B | Telegram Desktop 会话流（设备即会话、气泡带尾巴、右侧设备信息面板） | 否：**太重** | 三栏常驻同样重；会话叙事好，但横向空间与信息密度不划算 |
| A2 | A 的骨架 + 发送台（目标设备多选 chips、附件托盘、传输队列） | 否：架构变了 | 见 §4：终端不再选接收设备，「发送到指定设备」整条动作作废 |
| C | AirDrop / LocalSend 单屏面板（无侧栏、设备大卡片、拖放区、横向最近流） | 方向对、执行否：**太丑、太山寨** | 渐变色块 + 大圆角卡片 + 装饰性留白 = 没有产品身份的模板脸 |
| D | C 的语言 + 上传台（去掉定向发送） | 否：**仍太山寨** | 换内容不换皮，柔和渐变底与色块卡片的问题在视觉语言本身 |
| **E** | **产品自有 fluent 家族语言**（发丝线、6–8px 圆角、hover wash、3px 左侧选中条、JetBrains Mono 承载地址与哈希、单一强调色） | **采纳**，并追加 Ctrl+K 唤起汇总面板 | 视觉锚点来自代码里已有的 `QCopyStyleFamily`，不是外部借来或凭空拼的组件表 |

被否的共性教训：① 「太重」指常驻多栏 + 表格密度；② 「太山寨」指渐变占位块 + 无身份的大圆角卡片；③ 界面必须自带产品的**主动作**（上传/粘贴/转发），不能只画历史列表。

## 3. 方案 E 规格

### 3.1 两栏骨架（桌面与平板同一套 DOM）

左导航栏 236px（平板 212px），自上而下固定五件：

1. 品牌行：logo + QCopy + 连接状态点（三态）
2. **顶置搜索框**：点击开搜索面板，`Ctrl K` 角标
3. **聊天 tab**（计数）/ **文件 tab**（计数）
4. **当前配对信息卡**：中枢名称与状态、中枢地址、信任指纹、校验结果、终端数
5. 贴底 **设置 tab** + 一行同步状态

右栏为页面本体：聊天页（气泡流 + 底部上传条）、文件页（表格）、设置页（`macos` 家族分组卡）。窄窗可另开一档 72px 图标栏（默认不启用）。

### 3.2 四个必须存在的交互

| 交互 | 行为 |
| --- | --- |
| 点文件 | 预览窗从右往左滑入。**桌面推挤**（列表让出 50%，同时收起「类型」「来源」两列保持可读），**平板 64% 覆盖 + 遮罩** |
| 点图片 | 进入全屏图片显示器，照现有实现：左上「关闭」、右上「3 / 12」计数、未拉取时底部居中「下载」、双指缩放 + 左右滑动切换 |
| 右键文件 / 图片 | 桌面＝光标处上下文菜单；平板＝底部工作表 + 取消项。动作集与现有弹窗严格一致（见 §3.4） |
| `Ctrl+K` | 唤起屏幕级汇总面板（见 §3.3），浮在所有窗口之上，失焦即收起 |

### 3.3 Ctrl+K 唤起汇总面板

参考形态是 Paste 的底部卡片架，但它是**屏幕级浮层**，不是应用窗口内的一页：

- 占屏高 58%（平板 64%），从底部滑入
- 顶栏：搜索框（输入即筛选）+ 类型 tabs（全部 / 文本 / 图片 / 文件 / 收藏 / 新建片段）+ 终端筛选 + 更多
- 主体：横向滚动的卡片流，按分组排列（置顶 → 今天 · N 条）；卡片 = 类型色带 + 内容预览（文本截 5 行、图片缩略图带尺寸、文件大图标带大小与状态）+ 底部来源终端与时间；卡片撑满面板高度
- 底栏：`←` `→` 选择 · `Enter` 粘贴到前台应用 · `Ctrl+Enter` 转发到其他终端 · `Del` 删除 · 关闭
- 定位：现有 380×480 常驻小窗（`history_popup_page.dart`）的放大版，保留其键盘操作与「置顶 / 今天」分区语义

### 3.4 必须对齐的真实枚举与文案

- 内容类型 `ClipType`：`text` / `image` / `file_small` / `file_large` —— **没有「链接」这一类**，链接在数据里就是 text。UI 筛选收成「全部 / 文本 / 图片 / 文件」（`app_zh.arb:682-694`）
- 文件种类 `FileClipKind`：`document` / `image` / `archive` / `other`，对应图标三色编码 文档蓝 `#2563EB` / 图片紫 `#7C3AED` / 压缩橙 `#EA580C` / 其他灰（`file_clip_kind.dart`）
- 连接三态：online / reconnecting / offline，色值 `qcopy_ui_tokens.dart:41-56`（reconnecting 为 `#B45309`）
- 文案：用「**中枢**」「中枢地址」「指纹与信任」「当前信任指纹（前 8 字节）」「测试连接」「重新配对」；动作名用「打开」「**隔空分享**」「下载」「置顶 / 取消置顶」「**复制到剪贴板**」「删除」「取消」（`app_zh.arb`）
- 上下文菜单动作集按类型增减（`assistant_page.dart:810-880`）：文件 = 打开 / 隔空分享 / 下载 / 取消置顶 / 删除；图片 = 同上（无「打开」时以预览替代）；文本 = 置顶 / 复制到剪贴板 / 删除

## 4. 架构约束（决定了哪些 UI 不能存在）

- 终端是**纯终端**：所有内容上传到中枢，由中枢统一转发。因此**不存在「发给指定设备」**，任何目标设备选择器、设备会话列表、定向发送按钮都不该出现在终端 UI 里。
- 仅局域网：局域网中枢是唯一会话端点，文案不得出现「跨网」之类表述；用户自行穿透与产品无关。
- 敏感内容（密码管理器等）不上传中枢，仅本机保留——UI 上以「敏感 · 不上传」标记呈现，规则编辑留在设置页。

## 5. 落地对应点

| 新 UI | 替换 / 改造的现有实现 |
| --- | --- |
| 左导航栏 + 页面路由 | 新增持久外壳；`app.dart:156-161` 的断点从「只切密度」升级为「切布局」，`showsRail` 死 token 可以真正落地 |
| 聊天页上传条 | 替代 `assistant_input_bar.dart` 的「+ 弹 modal bottom sheet」 |
| 文件页表格 + 预览窗 | 替代 `file_list_page.dart` 单列 + AppBar 里的「下载中数量」 |
| Ctrl+K 汇总面板 | 放大并重写 `history_popup_page.dart`（380×480 → 屏幕级卡片架） |
| 上下文菜单 / 底部工作表 | 替换 `assistant_page.dart:810-880` 的 `showModalBottomSheet`，动作集不变 |
| 气泡宽度 | `bubbleMaxWidth=280` 必须改为按 surface 宽度推导，宽屏给到 560–600 |

## 6. 预览资产

独立 HTML 预览（浏览器 1:1，右上角切视口与配色，状态写进 URL 可分享）：

```
docs/design/previews/
  index.html                        目录页
  qcopy-ui-E-rail.html              方案 E（当前方向）
  qcopy-ui-A-workbench.html         方案 A
  qcopy-ui-A2-workbench-send.html   方案 A2
  qcopy-ui-B-telegram.html          方案 B
  qcopy-ui-C-airdrop.html           方案 C
  qcopy-ui-D-hub-upload.html        方案 D
```

方案 E 的状态参数：`#pg=chat|files|set`、`#open=pv|vw|sr|ctx`、`#scene=shelf`、`#vp=tablet`、`#th=dark`，可组合，例如 `#vp=tablet&pg=files&open=pv`、`#scene=shelf&th=dark`。
