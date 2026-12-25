# 韩剧圣地巡礼板块：Phase 0 架构审查报告

日期：2026-12-25　状态：只读审查，未改任何代码，等待确认。

## 1. 结论先说

计划书按"网站"写（Header、/anime 路由、SEO、PostGIS）。现有 AniTrip 是 **Flutter 应用**（iOS / Android / 桌面 Tauri / Web 构建），所以部分设计要改写：

| 计划书写法 | 现状 | 调整 |
|---|---|---|
| Header 模式切换 | 没有 Header，底部 4 个标签（探索/计划/地图/我的） | 切换器放在「探索」页和「地图」页顶部，状态全局共享 |
| /k-drama/... 独立 URL | Web 构建只有一个 index.html，Vercel 全部改写到它 | App 内用 `ContentMode` 状态；Web 深链可后做。SEO 页面放到 Phase 6，用独立静态页，不靠 Flutter |
| 共享 locations 表 + PostGIS | 没有服务端地点库。地点在本机 SQLite（Points），动漫数据来自第三方 anitabi | 韩剧数据放 Supabase Postgres（新表，只读公开），App 按需拉取。动漫继续走原路 |
| Admin 采集后台 | 没有后台。投稿审核靠 Supabase 控制台 | MVP 用 Supabase 控制台加导入脚本。独立 Admin 网页放 Phase 5 |

## 2. 现状清单

**技术栈**：Flutter（Dart ^3.12），flutter_map + maplibre，drift（SQLite）。后端只有 Supabase REST（邮箱验证码登录、favorites、submissions），没有 SDK。

**本地数据库**（`lib/data/local/app_database.dart`，schemaVersion 31）：
- Plans、PlanGroups、Works、Points、VisitRecords、AppSettingsEntries、AnchorCorrections、GpsTracks、GpsTrackSamples。
- Works 以 `bangumiId`（整数）标识作品，没有内容类型字段。Points 属于某个 Plan，是"计划里的副本"，不是全局地点。
- 加 `contentType` 列要走 drift 迁移，升到 v32。

**动漫数据源**：anitabi（非官方，`lib/data/anitabi_client.dart`）加 Bangumi API。这两个都只有日本动漫，不能复用到韩剧。

**地图**（`lib/map/`，28 个文件）：地图、聚合（map_marker_clustering）、附近雷达、导航启动、路线图层都已有。
- 默认中心写死京都 `LatLng(34.9671, 135.7727)`（pilgrimage_map_screen.dart:2014）。
- 导航只支持 Google / Apple / 高德 / 百度，**没有 NAVER、Kakao**。
- 路线用 Valhalla；iOS 路线覆盖文件只覆盖日本（tools/gen_routing_coverage.py）。韩国路线需另核实。

**收藏**：整份 JSON 存在 Supabase `favorites`，每用户一行。要区分内容类型，需在 JSON 里加字段，旧数据按 anime 处理。

**投稿**：`submissions` 表字段有 work_title、bangumi_id，没有内容类型。

**测试**：test/ 下 83 个文件。上次记录：393 通过，35 个早就失败（与本任务无关）。这是回归基线。

## 3. 可复用 / 要新增

| 模块 | 判断 |
|---|---|
| 地图、聚合、点位卡片 | 复用；给数据源加内容类型参数，中心点按模式切换 |
| 计划、路线、行程 | 复用；Works/Points 加 contentType（默认 anime） |
| 账号、收藏 | 复用；收藏 JSON 加类型 |
| 探索页 | 复用骨架；韩剧首页内容另写 |
| 导航启动器 | 扩展：加 NAVER、Kakao |
| 作品数据 | 新增：TMDB 客户端 |
| 地点数据 | 新增：Supabase 韩剧表和只读客户端 |
| 多语言 | 12 种语言的 arb；新增文案要补全，否则缺失语言回退英文 |

## 4. 数据库迁移方案（增量）

**Supabase（新增，不动旧表）**：dramas、drama_episodes、kr_locations、drama_scenes、location_media、location_sources、location_external_ids，字段按计划书 §4.2。
- 公开读策略只放行 `verification_status = 'verified'` 的行。
- 写入只用 service role（后台脚本），App 不可写。
- 图片表 license_type、permission_status 必填；来源不明的不返回给 App。
- 表名用 `kr_locations` 而不是 `locations`，避免日后与动漫地点混淆；等动漫地点也上云再合并。

**本机 drift v32**：Works、Points 各加 `content_type TEXT NOT NULL DEFAULT 'anime'`。旧数据自动是 anime。迁移前备份数据库文件。

## 5. 风险

1. **密钥外泄**：`lib/config/` 里 Bangumi API token 明文写在源码里。建议改成构建参数，并换新 token。（已有的问题，与韩剧无关，需要你决定是否处理。）
2. **TMDB 免费条款不含商用**。上架收费或带广告前要确认授权。
3. **NAVER 地图 / TourAPI 的 Key**：不能放进 App 包。地理编码走服务端脚本，App 只读结果。
4. **图片版权**：剧照默认不展示。MVP 只展示 TMDB 海报（带署名）和有明确授权的照片。
5. **导航入口**：NAVER、Kakao 用 URL scheme 或网页链接，不需要 Key。
6. **数据量**：MVP 要 100～200 个人工核实的点，这是主要工作量，不是代码。
7. 35 个旧失败测试会干扰回归判断，每阶段以"失败数不增加、失败名单不变"为标准。

## 6. 建议实施顺序

| 阶段 | 内容 | 验收 |
|---|---|---|
| 1 | `ContentMode` 全局状态、探索页和地图页切换器、地图中心按模式切换、drift v32 | 切换不丢登录；动漫测试失败数不增 |
| 2 | TMDB 客户端、韩剧搜索（韩/英/中）、作品详情 | 搜"도깨비"、"Goblin"、"鬼怪"都命中 |
| 3 | Supabase 建表、导入脚本、先手工录 1 部剧的 5～10 个点 | 一部剧关联多个点，图片有来源 |
| 4 | 韩国地图、聚合、筛选、地点详情、NAVER/Kakao 导航、路线 | 从作品进地图并生成路线 |
| 5 | AI 候选采集（只写待审核）、审核流程 | 候选有来源链接，未审核不公开 |
| 6 | SEO 静态页、数据来源与版权页 | 另议 |

## 7. 需要你确认的事

1. 接受"App 内模式切换，不做 /k-drama URL"（SEO 放 Phase 6 单做）。
2. 韩剧数据放 Supabase（新表），而不是塞进本机 SQLite。
3. Admin 后台 MVP 先用 Supabase 控制台加脚本。
4. 是否同时处理 Bangumi token 明文问题。
5. 确认后从 Phase 1 开始。
