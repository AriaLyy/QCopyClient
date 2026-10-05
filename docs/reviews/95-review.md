# Review — Issue #95

T-95 qcopy_app 骨架(单 Flutter app 合并第一步) · 分支 `feature/95` · merge → `releases/20261003/1.2` · Issue #95

## 任务

T-95 新建 `apps/qcopy_app`——**单 Flutter app 多平台**(统一页面+平台自适应),以 mobile 全量 lib 按目标结构迁移落位。实际完成范围超出原 T-95:mobile 侧的 platform/domain/services/di/页面同步就位(即 T-96 mobile 臂与 T-98 mobile 部分一并完成),desktop 臂与 DI 合流留 T-97。

## 目标结构落地

```
apps/qcopy_app/lib/
├─ main.dart(平台分派入口,暂为 mobile 链)
├─ core/{theme(qcopy_ui_tokens,Compact 改名),router(routes/app/startup_gate),di(mobile 六件)}
├─ platform/mobile/(12 平台实现)   ← T-96 mobile 部分提前完成
├─ domain/(seams 5+usecases 4)     ← T-98 提前完成
├─ services/(mobile 五件)          ← T-98 提前完成
├─ features/{pairing,assistant,settings,revoked}(mobile 页面)
├─ presentation/shared/(shared+widgets)
└─ l10n/(mobile 194 键 + generated)
宿主:android(applicationId→dev.qcopy.qcopy_app,minSdk29,分享 intent)+ windows + macos
```

## 迁移方法

一次性 node 脚本按映射表复制 mobile lib/test 73+52 文件:所有 import(含相对路径)解析为旧绝对路径→映射→重写为 `package:qcopy_app/新路径`;两遍修正(package: 路径的目录级/文件级映射补齐)。类改名 QCopyMobileApp→QCopyApp。

## 测试

- **503/503 全绿**(mobile 52 测试文件 15,208 行整体迁移,含 usecases/di/services/页面全部用例)
- `tsc` 无关;`flutter pub get`/`gen-l10n` 正常
- 验证期间发现并修复:测试侧三处类名引用、widgets 目录映射遗漏(脚本两遍修正机制捕获)

## 验收

| AC | 内容 | 结果 |
|----|------|------|
| AC-T95-1 | 目标结构落位(core/platform/features/services/presentation) | ✅ |
| AC-T95-2 | android+windows+macos 三宿主并存 | ✅ |
| AC-T95-3 | `flutter test` 全绿 | ✅ 503/503 |
| AC-T95-4 | applicationId dev.qcopy.qcopy_app | ✅ |
| AC-T95-5 | mobile_scanner Windows 臂验证 | ⏭ 移交 T-97(需 desktop 臂引入后构建) |

## 结论

打回次数 0;合并基座就绪,desktop 侧迁移(T-97)与页面合流(T-100~103)在此之上增量进行。
