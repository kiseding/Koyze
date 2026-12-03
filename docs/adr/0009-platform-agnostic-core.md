# ADR-0009: 核心代码不内置任何音乐平台

- 状态：已采纳
- 日期：2026-12-03

## 背景

早期版本把四家音乐平台（QQ、酷我、网易云、酷狗）连同汽水写死在编译期：每家一个
`*_source.dart`，加上各自的签名、加密、二维码解码与封面尺寸规则，还有一张
`platform_api_catalog.dart`。搜索、播放、封面、榜单、音质推断这些通用路径上，
到处都有 `switch (platform) { case 'tx': ... }` 这类分支。

这套做法的代价在维护时暴露得最清楚：

1. **接口一变就要发版**。平台改一个字段，得改代码、重新走六端打包与审核。
2. **代码里散落着域名与平台知识**。封面按 `R500x500`、`/120/` 改写，请求头按
   `y.qq.com` 加 Referer，音质按 `C400`/`M800` 猜码率——这些都不是「壳」该懂的事。
3. **测试锁死了内置名单**。断言「qq 必须带 y.qq.com 的 Referer」，等于把
   「代码认识 QQ」当成需求来保护。

## 决策

**`dev` 分支只保留与平台无关的壳。** 任何音乐平台的元数据 API 都必须来自用户
导入的 `platform.json`，代码不得按平台 id、平台域名或「默认某家平台」做特殊处理。

具体落点：

- 平台集合唯一来源是 `ImportedPlatformRegistry`（持久化在 `imported_platforms_v1`），
  启动时由 `PlatformApiOverrideRegistry` / `ImportedPlatformRegistry` 预载，
  且必须早于 `ProviderContainer` 建立。
- 平台「会什么」写成配置：请求怎么发（`PlatformApiCall` 的地址、参数、签名、
  多步提取）、歌单怎么解（`PlatformApi.playlist`）、封面怎么放大缩小
  （`PlatformApi.artwork` 的 `hosts`/`upgrades`/`fallbacks`）。执行器只有
  `ConfiguredPlatform` 一份，不认识具体平台。
- 界面上的平台名一律查 `ImportedPlatformRegistry.displayName/fullName`，
  不再走编译期映射；榜单页、榜单设置页、检测明细共用从配置派生的名称表。
- 请求头、封面候选、音质标签都从「当前导入的那份配置」读；没有配置就退回
  与平台无关的默认值（通用 UA、不加 Referer、按容器判无损/有损）。

**平台 JSON 是交付文件，不是源码。** 它可以留在工作区供用户下载
（`docs/platforms-five-bundle.json`），但不进入代码提交——它属于用户的运行期数据，
不是壳的一部分。

## 影响

- 删除了 `tx/kw/wy/kg_source.dart`、`kugou_sign.dart`、`wbd_crypto.dart`、
  `qrc_decoder.dart`、`platform_api_catalog.dart`、`platform_api_edit.dart`、
  `platform_api_override_store.dart` 及其测试。
- 顺带删掉两条无人引用的死链路：`SourceHealthMonitor`（枚举里写死五家平台与
  它们的首页地址）和 `SecureSourceEngine` + `SourceNetworkProxy`
  （白名单里写死平台域名、默认 Referer 写死 `y.qq.com`）。两者都在 `lib` 里
  没有任何调用方，只是让代码库看起来「认识平台」。
- 测试从「断言内置平台行为」改为「先注册配置，再断言配置生效」。这条改动本身
  就是约束的回归保护：如果有人再把平台知识写回代码，测试会先发现。
- 用户导入的行为不变；变的是**代码不再声称自己认识某家平台**。

## 遗留

- 登录仍是内置能力（四家扫码），未配置化。它依赖各家私有协议，不适合塞进
  通用的请求描述里。
- `platform.json` 里的 `sign`/`extract`/`then` 只覆盖了现有的这几家所需；
  出现新的签名形态时需要扩展配置语法，而不是加平台分支。
