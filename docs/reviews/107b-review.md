# Review — Issue #107(补丁)

T-107 附带修复:平台分派可测化 · 分支 `feature/107-fix` · merge → `releases/20261003/1.2`

## 根因(用户真机报告:run.sh windows 点刷新抛 iOS: 下迭代)

`kHostIsWindows`(真实宿主)前置分支**抢在** `debugDefaultTargetPlatformOverride` 之前——生产正确,但 flutter_test 纯 `test()` 的 defaultTargetPlatform 跟随宿主(Windows),导致旧测试的 Android/iOS 场景全部命中桌面臂(override fake 被绕过)。

## 修复

- `platform_providers.dart`:+ `_hostTarget()`——**先尊重 debugDefaultTargetPlatformOverride(可测),生产回落真实 OS**;四 provider(k/e/c/n+m)守卫改用 `_hostTarget()`
- 测试:iOS 组 setUp 强制 iOS;Android 组/notification 组/share 组强制 android(原隐式依赖宿主,现显式化)

## 测试

- 806/806 全绿(含 6 个旧 Android/iOS 断言恢复)+ analyze 0
- Windows 真机:guide 页「重新搜索」不再抛(桌面臂 BonjourMdns 生效)

## 结论

修复即契约:测试可强制任意平台臂,生产按真实宿主分派。
