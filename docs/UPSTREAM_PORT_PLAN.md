# 上游功能移植开发计划书（供 AI 查阅）

> 本文件由 AI 维护。每完成或变更一项，立刻更新「进度总表」和「变更日志」。
> 新会话开始前先读本文件，从第一个状态为 `TODO` / `DOING` 的任务继续。

## 0. 背景

- 本项目 `anitrip`（Flutter，当前 `1.1.6+25`）基于上游 [MiriaGo](https://github.com/BilyHurington/MiriaGo)（MIT 许可证）二次开发。
- 上游现状：`2.1.0+25`，最后提交 `4e04eea`（2026-11-10）。
- 上游源码对照目录（临时克隆，可能被清理）：`$KIROCREW_SCRATCH/MiriaGo`（每个会话的 scratch 路径不同，新会话需重新克隆）。丢失时重新执行：
  `git clone --filter=blob:none https://github.com/BilyHurington/MiriaGo.git $KIROCREW_SCRATCH/MiriaGo`
- anitrip 自有、上游没有的功能，移植时不得破坏：探索页 `lib/explore/`、行程规划 `lib/plan/trip_*`、
  智能分区 `plan_partition.dart`、GPS 轨迹 `lib/map/gps_track*.dart`、附近雷达 `nearby_radar_*`、
  离线瓦片 `lib/map/offline_tile_cache.dart`、13 语言 `lib/l10n/`、分享链接 `plan_share_*`。

## 1. 工作规则

1. 先读本地对应文件，再读上游同名文件；把上游代码改成适配 anitrip 的写法，不整文件盲目覆盖。
2. 上游文案是硬编码中文的，移植时改用 `AppLocalizations`（模板是 `lib/l10n/app_zh.arb`），至少补 zh、zh_Hant、en、ja。
3. 不新增依赖，除非任务写明。上游用了 `lucide_icons_flutter`，anitrip 没有，改用 Material `Icons`。
4. 工作区有用户未提交的改动（`plan_export_v2.dart`、`plan_import_package.dart`、`plan_share_link.dart`、`web/plan.html`、`pubspec.*` 等）。不要回退、不要顺手改它们。
5. 每个任务做完：`flutter analyze` 无新增问题、相关测试通过，再把状态改为 `DONE` 并写变更日志。
6. 不自动提交 git，除非用户要求。

## 2. 进度总表

状态：`TODO` 未开始 / `DOING` 进行中 / `DONE` 已完成 / `SKIP` 决定不做 / `BLOCKED` 受阻。

| ID | 优先级 | 任务 | 状态 | 上游参考文件 | 本地落点 |
|---|---|---|---|---|---|
| P1 | 中 | 记录详情页：参考图/实拍「滑动对比」 | DONE | `records/photo_compare_slider.dart`、`records/visit_record_detail_screen.dart` | `lib/records/` |
| P2 | 中 | 相机构图线（九宫格、对角线） | DONE | `camera_reference/camerawesome_reference_screen.dart`（`_CompositionGuidePainter`、`_GuideButtons`） | `lib/camera_reference/`、设置存储 |
| P3 | 高 | 步行路线分段缓存（Valhalla），离线可用 | DONE | `map/valhalla_route_client.dart`、`map/route_leg_cache.dart`、`map/route_leg_store_*.dart`、`data/valhalla_service_config.dart`、`data/public_http.dart` | `lib/map/`、`lib/data/` |
| P4 | 中 | 行程路线画在地图上（编号、分组颜色） | DONE | `map/plan_route_layer.dart`、`map/map_colors.dart` | `lib/map/pilgrimage_map_screen.dart`；与 `plan/trip_itinerary.dart` 对接 |
| P5 | 高 | 按组「离线准备」：地图区域 + 路线 + 参考图 | DONE（方案 A） | `plan/offline_prep*.dart`、`map/offline_map_regions.dart`、`map/offline_map_registry_*.dart` | 先决定与 `offline_tile_cache.dart` 的合并方案 |
| P6 | 高 | App 内导航（朝向、进度、路线确认页） | DONE（多站点；无单独确认页） | `map/in_app_navigation_screen.dart`、`navigation_heading.dart`、`navigation_progress.dart`、`navigation_route_confirm_screen.dart` | `lib/map/` |
| P7 | 高 | 持续定位与朝向箭头 | DONE（含指南针） | `map/map_location_tracker.dart`、`map/current_location_resolver.dart` | 与 `gps_fix_stream.dart` 对接，避免重复订阅 |
| P8 | 中 | 地图图层面板（开关会被记住） | DONE | `map/map_layers_panel.dart`、`map/map_style_store_*.dart` | `lib/map/` |
| P9 | 中 | 点位聚合并显示完成进度 | DONE | `map/map_marker_clustering.dart`、`map/map_marker_scale.dart` | `lib/map/` |
| P10 | 中 | 链接导入计划（GitHub release 直链） | DONE | `plan_transfer/plan_link*.dart` | `lib/plan_transfer/`；注意与 `plan_share_link.dart` 区分 |
| P11 | 中 | 大计划包流式导入导出、后台执行 | DONE | `plan_transfer/plan_import_stream.dart`、`plan_transfer_background*.dart`、`plan_export_zip_source.dart` | `lib/plan_transfer/`（用户有未提交改动，先确认） |
| P12 | 中 | 实拍照片位置选择与保存 | DONE | `camera_reference/photo_location*.dart` | `lib/camera_reference/` |
| P13 | 低 | 缓存清理页、应用文件回收 | TODO | `settings/reference_cache_cleanup_page.dart`、`data/app_file_reclamation*.dart`、`data/reference_cache_cleanup.dart` | `lib/settings/`、`lib/data/` |
| P14 | 低 | 大图解码限制，防内存崩溃 | TODO | `data/bounded_image_decoder.dart`、`widgets/bounded_image.dart` | `lib/data/`、`lib/widgets/` |
| P15 | 低 | Anitabi 地址远程配置 | TODO | `data/anitabi_endpoint_sync.dart`、`data/anitabi_remote_state.dart` | `lib/data/` |
| P16 | 低 | 暗色模式、大字体、对话框细节修复 | TODO | `widgets/app_*`、`widgets/input_dialog.dart`、`widgets/responsive_button.dart` | 按需逐项挑 |

建议顺序：P1 → P2 → P3 → P4 → P7 → P6 → P5 → P8/P9 → P10–P12 → P13–P16。
P3、P5、P6、P7 互相依赖：P3 提供路线数据，P6 使用它，P5 打包它。

## 3. 任务细节

### P1 滑动对比
- 新增 `lib/records/photo_compare_slider.dart`：左参考图、右实拍，拖动分隔线；支持键盘左右键、无障碍朗读。
- `visit_record_detail_screen.dart` 的 `_RecordComparisonPanel` 增加「上下对比 / 滑动对比」切换，默认上下对比（保持原行为）。
- 验收：`flutter analyze` 干净；新增 `test/photo_compare_slider_test.dart` 通过。

### P2 构图线
- 上游在相机屏幕里有九宫格和对角线两个开关，用 `CustomPaint` 画白线，选择写入设置。
- 先读本地 `camerawesome_reference_screen.dart` 的预览叠加层和设置模型 `AppSettings`，再加字段与开关。

### P3 步行路线缓存
- 上游流程：相邻两站调 Valhalla 取步行路线，结果按站点对存本地；离线时拼接缓存段；限流与服务端上限已在上游处理。
- 先做纯 Dart 部分（客户端、缓存、存储）并写单测，再接地图。

#### P3 / P4 当前状态与下一步
- 已移植并通过测试（35 项）：`lib/map/valhalla_route_client.dart`、`route_leg_cache.dart`、`route_leg_store_io.dart/_stub.dart`、
  `plan_route_layer.dart`、`lib/data/valhalla_service_config.dart`；测试 `test/valhalla_route_client_test.dart`、`route_leg_cache_test.dart`、`plan_route_layer_test.dart`。
- 适配改动：删除 `map_colors.dart`（anitrip 没有暗色主题，直接用 `AppColors`）；`PilgrimagePoint` 加 `hasCoordinate => true`；
  `route_leg_cache.dart` 里用私有 `_routeGroups` 代替需要 `BuildContext` 的 `planGroupBuckets`。
- 上游错误提示是写死的中文（`valhallaErrorMessage`），接界面时要改走 l10n。
- **下一步**：① 在 `pilgrimage_map_screen.dart`（2381 行）里加载 `RouteLegCache`，把 `buildPlanRoute` 的结果画成 flutter_map / maplibre 图层；
  ② 设置里加 Valhalla 服务地址；③ 与 `plan/trip_itinerary.dart` 对接，避免两套路线数据；④ 计划包带上缓存路线段（上游 `plan_package` 里的 `routeLegs`，用户对 `plan_export_v2.dart` 有未提交改动，先确认）。
- **隐私**：请求路线会把站点坐标发给 `valhalla1.openstreetmap.de`，上线前要更新 `docs/legal` 隐私说明（上游 `docs/privacy.md` 有现成写法）。

### P5 离线合并方案（待决定）
- anitrip 已有 `offline_tile_cache.dart`（瓦片缓存）。上游有 `offline_map_regions` + registry（按区域下载并登记）。
- **已定：方案 A**（2026-12-24）。保留 anitrip 的瓦片缓存与 ToS 规则：`map_tile_config.dart` 的 `offlineCachingAllowed` 只允许「自定义 XYZ + 开启缓存」离线保存，
  OSM / OpenFreeMap 等第三方底图一律不下载。上游的 MapLibre 区域下载（`offline_map_regions` + registry）不移植。

## 4. 变更日志（新的写在最上面）

- 2026-12-25：接上 Supabase。用户的 Supabase 账号（gamesushi's Org，Free）里已经有项目 `anitrip`（东京 ap-northeast-1，ID `fxwqupzhemoeivrapttr`），表 `favorites`、`submissions`、视图 `public_spots`，存储桶 `submission-photos`（5 MB、image/jpeg、2 条策略）和邮件模板的 `{{ .Token }}` 都已建好。免费版最多 2 个项目（另一个是 `margin`），所以没有新建。
  - 地址和公开的 anon key 存在 `supabase.defines.json`（已加入 `.gitignore`），用法：`flutter run --dart-define-from-file=supabase.defines.json`。anon key 的 role 已核对为 `anon`；用它请求 `public_spots` 返回 200，请求 `favorites` 返回空数组（行级安全生效，匿名读不到别人的收藏）。
  - 模拟器里用这组配置重新编译安装了完整版。没有真实发过验证码：要用户自己的邮箱。
  - 发现工作区里有别人（另一个会话或用户）正在改的未提交内容：登录凭证改存 Keychain（`lib/account/`、`pubspec.yaml`、`ios/Podfile`、`AndroidManifest.xml` 等）。这不是我改的，没动。

- 2026-12-25：修复 l10n 键 `reference2` 未翻译（中文界面显示 "Reference"）。zh 改为「参考图」，与「巡礼图」对应；es/fr/it/ms/pt/ru/th/vi 也补了译文。用在确认页参考图标签、调色页、相机里的参考图按钮提示。

- 2026-12-25：P12 模拟器实测（iPhone 17 / iOS 26.5）。模拟器没有相机，所以新增测试入口 `test_driver/photo_location_app.dart`：用一个按钮代替快门，生成一张 JPEG，之后走真实流程（首次询问、真实定位、确认页、保存）。驱动脚本 `test_driver/photo_location_smoke.dart`，5 步全部通过：
  - 首次拍照弹出询问；选「确认时重新定位」后确认页显示「已获取位置，误差约 5 米」；
  - 保存后从照片 EXIF 读回 34.8843, 135.8000，与 `simctl location` 设置的位置一致；第二次拍照不再询问；
  - 「跳过」没测到：模拟器定位太快，按钮来不及出现（单元测试已覆盖）。
  - 跑法：`xcrun simctl privacy <设备> grant location app.anitrip.anitrip`、`xcrun simctl location <设备> set 34.8843,135.8000`；用 xcodebuild 加 `FLUTTER_TARGET=test_driver/photo_location_app.dart` 编译安装；VM 地址从 `xcrun simctl spawn <设备> log show --predicate 'eventMessage CONTAINS "Dart VM service"'` 找；再 `VM_URL=... dart run test_driver/photo_location_smoke.dart`。
  - 状态条文字加了 key `photo-location-label`，方便驱动读取。
  - 顺带看到：中文界面下确认页参考图的标签显示英文 "Reference"，是之前就有的文案问题，未改。

- 2026-12-25：P12 完成（实拍照片写入 GPS 位置）。
  - `lib/camera_reference/photo_location.dart`：4 种策略（第一次拍照时询问 / 不记录 / 用最近一次定位 / 确认时重新定位）；最近定位要求 15 分钟内、误差 ≤ 250 米，否则重新定位；`addPhotoLocationToJpeg` 用 `image` 包只改 EXIF，不重新编码画面，保留方向等原有 EXIF。纬经度写成标准的度分秒有理数（上游 `image` 的 `setGpsLocation` 写成 double，苹果读不出，所以没用它），另写海拔、UTC 日期时间、水平误差。已用 macOS ImageIO 读回核对。
  - 与上游的差别：上游通过原生代码（Swift/Kotlin 通道）写 EXIF；这里纯 Dart 实现，不改原生代码。上游复制一份再写，这里先写临时文件再原地替换（`photo_location_save_io.dart`），失败时原图不变。
  - `lib/camera_reference/photo_location_widgets.dart`：首次拍照询问面板（选择会记住，关掉面板只算这张不记录）、确认页状态条（定位中可跳过、失败可重试）、策略名称。
  - 确认页 `visit_record_confirmation_screen.dart`：定位中保存按钮不可用；保存时先写位置，再建记录、备份相册，所以相册里的照片也带位置。写入失败会在提示里说明。只对 App 内拍的照片生效，从相册选的不改。
  - 设置：相机设置页新增「照片位置」下拉框，存进 `ExtraPrefs.photoLocationStrategy`（不改数据库）。
  - 隐私：`docs/legal/privacy_policy.html` 中英文各加一条；`Info.plist` 和 en/zh-Hans/zh-Hant/ja 的 `InfoPlist.strings` 定位用途说明加上「写进照片」。其他 9 种语言的用途说明还是旧文案。
  - 新增 l10n 键 `photoLocation*`（zh/zh_Hant/en/ja）。
  - 测试 `test/photo_location_test.dart`（13 项：写入读回、南纬西经、方向和画面数据不变、非 JPEG 不动、最近定位三种情况、策略容错、确认页等待定位后写入、跳过、无权限提示、关闭时不显示、首次询问只问一次）。全量 445 通过，35 失败（改动前就有）。

- 2026-12-25：P11 完成（大计划包后台导入导出）。
  - `lib/plan_transfer/plan_transfer_background*.dart`：`runPlanTransferTask` 在 worker isolate 里跑解压/压缩；`PlanTransferCancellation` 取消时直接杀掉 isolate。网页版没有 isolate，原地执行。
  - 导出：`plan_export_v2.dart` 先收集条目（`PlanExportZipSource`：内存字节或文件路径），再在 worker 里一次性压缩，输出缓冲按总大小预分配。下载来的图片和内置图片先落到临时文件夹（`PlanExportAssetSpool`，前缀 `anitrip_export_`），避免字节跨 isolate 复制；导出结束删除。
  - 导入：本地文件由 worker 自己按路径读取（`readPlanImportPackageFromPath`）；链接导入下载后的字节用 `readPlanImportPackageInBackground`。导入导出页离开或返回时取消进行中的任务。
  - 启动清扫：`app_shell.dart` 启动时删除 1 小时前遗留的 `anitrip_export_*` 临时文件夹（App 在导出中途被杀时留下）。
  - 小包（< 4 MiB）不进 worker，原地处理：起 isolate 比直接解压还慢；同时修复了链接导入的界面测试卡死（widget 测试是假时钟，真 isolate 的回调永远等不到）。
  - 与上游的差别：没有搬上游的分块流式 ZIP 读取，整个包仍一次读进内存（在 worker 里）。
  - 测试 `test/plan_transfer_background_test.dart`（7 项：worker 返回值、错误传回、取消立即停止、已取消不启动、小包/大包读取、按路径读取、启动清扫只删旧文件夹）。全量 432 通过，35 失败（`anitabi_client_test`、`image_viewer_screen_test`、`widget_test` 里的 Anitabi 导入，改动前就有）。

- 2026-12-25：P10 完成。
  - `lib/data/public_http.dart`：移植上游 `sendPublicGet` / `getPublic` / `isPublicWebUri` / `isLocalOrPrivateHost`（自己跟重定向，每一跳都拒绝本机、局域网、保留地址和各种数字 IP 写法）。
  - `lib/plan_transfer/plan_link.dart`：链接解析（任意 https 文件；github.com 仓库 → 最新发布；`/releases/tag/…`；`/releases/download/…`；`/blob/…` 转 raw；`/raw/…`），
    GitHub 发布资源列表（.sjhplan 在前，再 .zip），下载到内存（上限 300 MB，可取消，有进度），`plansInDownload`（计划包直接用；普通 zip 里的多个 .sjhplan 列出来选）。错误用 `PlanLinkError` 枚举，界面翻译。
  - `lib/plan_transfer/plan_link_import_screen.dart`：输入/粘贴 → 读取 → 多文件时选择 → 下载 → 复用现有 `PlanImportPreviewScreen` 预览后导入。支持 `initialLink`（以后可接深链）。网页版提示不可用（浏览器跨域限制）。
  - 入口：导入导出页「导入文件」下方新增「从链接导入」。新增 l10n 键 `planLink*`（zh/zh_Hant/en/ja）。
  - 与上游的差别：没有移植后台 isolate 读取和临时文件（P11 的内容）；没有桌面 Tauri 下载。已用真实 GitHub API 核对返回字段。
  - 顺带修复 `test/offline_prep_test.dart` 里写死日期（12 月 24 日）的响应头，过了一天就失败；改为当前时间。
  - 测试 `test/plan_link_import_test.dart`（12 项：解析、拒绝局域网地址、拒绝重定向到局域网、发布资源排序、zip 内多计划、404 区分、界面选文件→下载→预览、错误提示）。
- 2026-12-25：模拟器自动测试（iPhone 17 / iOS 26.5）。脚本 `test_driver/smoke_test.dart`（足迹地图、导入收藏、对比图作品色、按组导航、图层面板、路线服务设置，共 8 步），最终 8/8 通过。过程中发现并修复：
  1. **App 启动即闪退**：加了 `flutter_compass` 后没提交 `pod install` 生成的 `[CP] Embed Pods Frameworks` 构建阶段，框架没打进包。已保留 `ios/Runner.xcodeproj/project.pbxproj` 的新改动（同时去掉了一个重复的 MapLibre dSYM 阶段）。
  2. **「数据源设置」页整页报错变红**（改动前就有）：`_OfflineTileCacheCardState._refreshSize` 用箭头函数把 Future 交给了 `setState`。已改成块函数，并加测试 `test/map_settings_page_test.dart`。
  3. `test_driver/app.dart` 改用 `package:flutter_driver/driver_extension.dart`，现在能编译。
  - 说明：flutter_driver 截图拍不到 MapLibre 原生地图层，截图里地图底色是灰的，用 `simctl` 截图能看到底图。
- 2026-12-25：C9 补完（采纳的投稿上地图）。`SupabaseApi.publicSpots()` 用公开 key 读 `public_spots` 视图；`lib/submissions/community_spots.dart`（`CommunitySpotStore`：6 小时内不重复请求，结果存 `community_spots.json`，断网保留旧数据）；
  地图新增紫色「社区投稿地点」图层（`MapLayerPrefs.communitySpots`，默认开，未配置后端时不显示开关），点开可导航。`docs/BACKEND_SETUP.md` 补建视图 SQL。测试 `test/community_spots_test.dart`（3 项）。
- 2026-12-25：C6 补完（导入外部收藏）。`lib/favorites/favorite_import.dart`（Bangumi `/v0/users/{name}/collections` 分页，想看/在看/看过；AniList GraphQL `MediaListCollection`，去重；上限 500）、`favorite_import_sheet.dart`；
  入口：「我的收藏」右上角下载图标。AniList 作品用 `anilist:<id>` 作 key，没有 Bangumi 编号，地图上找不到（界面有说明）。已用真实接口核对过返回格式。测试 `test/favorite_import_test.dart`（4 项）。
- 2026-12-25：C5 完成。`lib/records/footprint_map_screen.dart`（`footprintsByDay` 按本地日期分组、时间排序；地图上按顺序编号、虚线连起来，叠加当天 GPS 轨迹；底部日期标签可切换「全部」）。入口：「我的 → 足迹」顶部「足迹地图」。测试 `test/footprint_map_test.dart`（2 项）。
- 2026-12-25：C4 完成。`lib/records/work_color.dart`（缩小到 48 像素宽，按色相分 12 档取最多的鲜艳色，再调成适合做边框的亮度）；`comparison_exporter_io.dart` 抽出 `loadComparisonReferenceBytes`；
  对比图导出面板打开时后台取色，取到就多一个「作品色」边框选项。测试 `test/work_color_test.dart`（3 项）。
- 2026-12-25：P7 补完。新增依赖 `flutter_compass: ^0.8.1`（`pubspec.yaml`、`pubspec.lock`、`ios/Podfile.lock` 已更新；Android 插件自带 namespace）。
  `MapLocationFollower` 新增 `headingFactory`：速度 < 1.5 m/s 用指南针方向，更快时用 GPS 行进方向；变化小于 2° 不刷新；停止跟随时一起取消指南针订阅。
  测试新增 1 项。iOS 模拟器编译通过（模拟器没有指南针，真机未验证）。
- 2026-12-25：P6 补完。
  - `InAppNavigationScreen` 支持 `stops`（按顺序多站）和 `onArrive` 回调：顶部卡片显示「第 N/M 站」，到达后出现「下一站：X」，从当前位置重新规划。
  - 新增 `lib/map/navigation_chooser.dart`：`groupStopsFrom`（从该点到组末、跳过已完成）与 `chooseNavigation`（App 内 / 按顺序导航本组 / 外部地图）。地图页改用它。
  - 点位详情页 `PointDetailSheet` 新增可选 `settings`、`plan`；给了 `settings` 就走同一个选择框。计划页和地图页已传入。
  - 测试：导航页新增多站 1 项，`test/navigation_chooser_test.dart` 2 项。
- 2026-12-25：P3 补完。
  - 新增 `lib/settings/extra_prefs.dart`（`ExtraPrefs`，存到 `extra_prefs.json`，不改数据库表）：`valhallaBaseUrl`、`compositionGuide`。
  - 设置 → 地图页新增「步行路线服务」（`_RoutingServiceSection`，校验 http/https，可恢复默认）；地图缓存、离线准备、App 内导航全部改用 `ExtraPrefs.instance.valhallaUrlOrDefault`。
  - 计划包带路线：`plan_export_v2.dart` 增加 `routeLegs` 参数、写 `route_legs.json`、manifest 记数；`plan_import_package.dart` 读回并只保留连接本计划站点、且通过 `importedRouteLeg` 检查的段；
    `import_export_screen.dart` 导出时带上本机缓存段；`plan_import_preview_screen.dart` 导入后写入 `RouteLegCache`。测试 `test/plan_package_route_legs_test.dart`（2 项）。
- 2026-12-25：P2 补完。构图线模式存入 `ExtraPrefs`，`main.dart` 启动时 `restoreCompositionGuide()`；横屏左侧栏新增切换按钮（参考图按钮下方）。测试新增「重启后记住」1 项。
- 2026-12-24：探索美化 + 收藏 + 账号 + 投稿（对应 `docs/COMPETITOR_ANIMAP_REPORT.md` C6–C9）。
  - 通用：`lib/data/local_json_store.dart`（io 文件 / web localStorage / 内存），收藏、账号、投稿都用它。
  - 收藏：`lib/favorites/`（`favorites_store.dart` 作品按 `bgm:<id>` 或 `work:<id>` 去重，地点存快照；`favorite_button.dart`；`favorites_screen.dart` 两个标签、左滑删除、点开跳地图）。
    入口：探索页作品卡右上角 ♡、地图点位卡片、点位详情页、「我的」收藏行（替换原「敬请期待」）。`MapFocusRequest.spot` 新增，点收藏地点直接定位到地图。
  - 探索：`lib/explore/widgets/featured_carousel.dart`（点位最多的 5 部带封面作品，6 秒自动翻页，用户触摸后停止，尊重减少动态效果）；标题下副标题；有收藏时显示「我的收藏」行；`WorkCard` 的海报改为公开组件 `WorkPoster`。
  - 账号：`lib/account/supabase_api.dart`（纯 http 调 Supabase Auth / PostgREST / Storage，无新依赖）、`account_controller.dart`（邮箱 6 位验证码登录、令牌自动刷新、昵称、收藏双向合并、退出、注销）、`account_screen.dart`。
    入口：「我的」头像或名字。地址和 anon key 通过 `--dart-define=ANITRIP_SUPABASE_URL/ANITRIP_SUPABASE_ANON_KEY` 注入；未配置时页面提示，其余功能照常。
  - 投稿：`lib/submissions/`（`submission_store.dart` 本机排队、登录后上传照片和记录、拉取审核状态；`submit_spot_screen.dart` 表单 + 地图拖动选点；`my_submissions_screen.dart`）。入口：账号页「我的投稿」。
  - 后端：`docs/BACKEND_SETUP.md`（建表 SQL、RLS、照片桶策略、`delete_my_account` 函数、上架注意事项）。隐私政策（`docs/legal/privacy_policy.html` 与 App 内 `lib/settings/legal_documents.dart`）已补账号、投稿、步行路线三项。
  - 测试：`favorites_store_test.dart`（4）、`account_backend_test.dart`（4，假 Supabase 服务器）、`account_ui_test.dart`（3）。全量 393 通过、35 失败（同前）。模拟器已看过探索、收藏、账号页、投稿表单。
  - **未做 / 风险**：没有真实 Supabase 项目，登录和上传只在假服务器上测过；登录凭证存普通文件不在 Keychain；投稿采纳后并入地图的流程没做；外部收藏导入没做；新文案只有 zh/zh_Hant/en/ja。
- 2026-12-24：参考 Animap 做了三项优化（分析见 `docs/COMPETITOR_ANIMAP_REPORT.md`）。
  - C1 地图比例尺：`lib/map/map_scale_bar.dart`（flutter_map `Scalebar`，公制，白色描边），主地图左下、导航页左上。
  - C2 点亮城市：`lib/profile/city_progress.dart`（`cityProgressFor`：按城市统计已打卡点位数 / 总点位数，含已不在计划里的打卡点；已点亮在前、完成度高的在前）；
    `profile_screen.dart` 城市栏改为「已点亮 X/Y 座城市」+ 每城进度条。测试 `test/city_progress_test.dart`（3 项）。
  - C3 从相册补打卡：`lib/records/photo_backfill.dart`（EXIF 度分秒换算、0,0 过滤、150 m 内最近点位匹配）、`photo_exif_location_io.dart / _stub.dart`（读 JPEG GPS）、
    `photo_backfill_screen.dart`（多选照片 → 自动匹配 → 可手动改点位或取消 → 复制照片并 `createVisitRecord`，`referenceMode: 'backfill'`，可选同时标为已完成）。
    入口：「我的 → 足迹」顶部「从相册补打卡」（无记录时在空态下方）。测试 `test/photo_backfill_test.dart`（4 项，含真实 JPEG 写入 GPS 再读回）。
    **风险**：iOS 用 `pickMultiImage(imageQuality: 95)` 让系统返回带元数据的 JPEG，是否保留 GPS 未在真机验证；Android 10+ 的系统选择器默认抹掉位置（需要 `ACCESS_MEDIA_LOCATION`，未加），这时只能手动选点位。HEIC 原图读不到位置。
  - 新增 l10n 键 `profileCitiesLit`、`profileCityPoints`、`backfill*`（zh/zh_Hant/en/ja）。全量 382 通过、35 失败（同前）。
- 2026-12-24：修导航镜头跳回。`in_app_navigation_screen.dart` 新增 `_overviewAnchor` 和 `overviewReleaseMeters = 25`：规划好路线后保持全程视图，
  用户离起点走出 25 m 后才开始跟随；全程视图期间显示「回到当前位置」按钮（key `navigation-recenter`），点了立即跟随。全程视图底部留白 220 → 280，避免被底部卡片挡住自己的位置。
  新增测试「the route overview stays until the user walks away」（去掉修复时会失败）。模拟器复测：起点和终点都在屏幕内。
- 2026-12-24：iOS 模拟器（iPhone 17，iOS 26.5，Xcode 27.2）实测 P3–P9：聚合徽章、点击放大、图层面板与开关记忆（重启后仍在）、
  离线准备（真实请求 Valhalla，宇治站附近组 5 段路线全部缓存，参考图 6 张下载完成）、缓存后路线沿街道显示、App 内导航（中文转向提示、剩余距离/分钟）均正常。
  - 发现的小问题：导航页开始时先缩放到整条路线，第一次定位更新后镜头又跳回自己位置，终点可能出屏。**已修**（见下一条）。
  - 构建备注（给后续 AI）：在 Kiro Crew 沙箱里 `flutter build ios` 会因 SPM `sandbox-exec` 失败。可直接用
    `xcodebuild -workspace ios/Runner.xcworkspace -scheme Runner -sdk iphonesimulator -IDEPackageSupportDisableManifestSandbox=YES -IDEPackageSupportDisablePluginExecutionSandbox=YES IPHONEOS_DEPLOYMENT_TARGET=15.0 build`；
    Pods 不同步时先 `pod install`（会改 `project.pbxproj` 里 dSYM 阶段的 ID，构建后已还原）。驱动截图用 `FLUTTER_TARGET=<driver入口>`；
    现有 `test_driver/app.dart` 用的是旧的 `flutter_driver.dart` 导入，编译会失败，应改为 `package:flutter_driver/driver_extension.dart`（未改）。
- 2026-12-24：P9 完成。
  - `lib/map/map_marker_clustering.dart`：移植上游 `clusterMapMarkers`（网格分桶、按屏幕像素距离合并、`keepSeparate` 放最后）和完成进度环画笔；
    徽章 `MapMarkerClusterBadge` 重写（去掉 lucide 和写死中文，文案由调用方传入）；新增 `mapClusterMaxZoom = 16`、`mapClusterRadiusPixels = 56`、`nextClusterZoom`。
    未移植：重合点位翻页器、`map_marker_scale.dart`（anitrip 没有标记大小设置）。
  - `pilgrimage_map_screen.dart`：标记层构建拆成 `spotMarker` / `clusterMarker` 两个局部函数；新增 `_clusterZoomStep`（按 1/4 级缩放变化才重新聚合）和 `_clusterSpots`。
    缩放 < 16、未开缩略图时聚合；当前选中的点不并入聚合；点聚合徽章放大两级（最多到 16.25）。徽章外环灰色部分 = 已完成比例，全部完成时整枚变灰。
  - 新增 l10n 键 `mapClusterSemantics`（zh/zh_Hant/en/ja）。新增 `test/map_marker_clustering_test.dart`（5 项）。全量 374 通过、35 失败（同前）。
- 2026-12-24：P8 完成。
  - `lib/map/map_layer_prefs.dart`（+ `_store_io.dart` 存到 `map_layers.json`，`_store_stub.dart` Web 只存内存）：缩略图、行程路线、隐藏已完成点位、GPS 轨迹线 四个开关，坏文件逐项回退默认值，保存失败不抛错。
  - `lib/map/map_layers_panel.dart`：底部面板（上游的宽屏浮动卡片未移植）。
  - `pilgrimage_map_screen.dart`：原"缩略图"和"推荐路线"两个浮动按钮合并为一个「图层」按钮（key `map-layers-button`）；
    `_showThumbnailMarkers` / `_showRecommendedRoutes` 改为读 `_layers`；新增「隐藏已完成点位」过滤（与「隐藏未勾选作品」叠加，当前选中点仍保留）和「GPS 轨迹线」显示开关。
  - 新增 l10n 键 `mapLayersTitle`、`mapLayer*`（zh/zh_Hant/en/ja）。原 `tooltipShowThumbnailMarkers` 等键不再使用但未删除。
  - 新增 `test/map_layer_prefs_test.dart`（4 项）。全量 369 通过、35 失败（同前）。
- 2026-12-24：P5 完成（方案 A，自写，未照搬上游）。
  - `lib/plan/offline_prep.dart`：`groupTileBounds`（点位外扩 400 m）、`tileCountFor` / `tilesFor`（z14–17，上限 2500 张）、
    `offlineStatusesFor`（每组：缺几张参考图、缺几段步行路线、地图可否下载）、`prefetchTiles`（用图层同一 URL 写入 flutter_map 的 `MapCachingProvider`，新鲜的跳过，逐张请求间隔 40 ms）、
    `prepareGroupOffline`（参考大图 → 步行路线 → 允许时下载瓦片）。
  - `lib/plan/offline_prep_sheet.dart`：底部面板，每组一张卡片，显示三项状态、"准备"按钮、进度和结果。入口：计划页右上角「…」菜单 →「离线准备」（`plan_screen.dart` 新增 `_PlanMenuAction.offlinePrep`）。
  - 新增 l10n 键 `planOfflinePrep`、`offlinePrep*`（zh/zh_Hant/en/ja）。新增 `test/offline_prep_test.dart`（4 项）、`test/offline_prep_sheet_test.dart`（1 项）。全量 365 通过、35 失败（同前）。
  - 未做：瓦片"已下载多少"的状态（只在下载时跳过已有的，面板不显示已缓存数量）；计划包导出时带上路线段；未在真机验证。
- 2026-12-24：P6 完成（简化版）。
  - 原样移植 `lib/map/navigation_progress.dart`（路线吸附、到达半径、偏航阈值）及 `test/navigation_progress_test.dart`（9 项）。
  - 重写（未照搬上游 2192 行版本）`lib/map/in_app_navigation_screen.dart`：定位 → 请求 Valhalla 步行路线 → 跟随定位 → 显示下一步指示、剩余距离、预计分钟 →
    偏离路线自动重新规划（至少间隔 20 秒）→ 到达时弹卡片。无网络时用 `offlineRouteFromCache`（缓存段；终点 2 km 内可直线）。手动拖地图后停止跟随，出现「回到当前位置」按钮。
  - 新增 `lib/map/current_location_marker.dart`（从地图页抽出，两个页面共用）。
  - `pilgrimage_map_screen.dart`：点"导航"先弹选择：「App 内导航」或「外部地图 App」（原行为保留为 `_openExternalNavigation`）。
  - `valhalla_route_client.dart` 加 `language` 参数与 `valhallaLanguageFor(Locale)`，转向提示跟随 App 语言（之前写死 en-US）。
  - 新增 l10n 键 `nav*`（zh/zh_Hant/en/ja）；新增 `test/in_app_navigation_screen_test.dart`（6 项）。全量 360 通过、35 失败（同前）。
  - 未做：上游的「路线确认页」（多站点顺序导航、选组）、屏幕常亮、语音播报、指南针朝向；点位详情页 `point_detail_sheet.dart` 里的导航按钮仍只开外部 App；未在真机验证。
- 2026-12-23：P7 完成（简化版）。新增 `lib/map/map_location_follower.dart`（定位流 + 朝向判断）与 `test/map_location_follower_test.dart`（2 项通过）。
  `pilgrimage_map_screen.dart`：点一次"定位"成功后开始持续跟随；地图页不可见或 App 切后台时停止，回来后恢复；
  当前位置圆点在移动时（速度 ≥ 0.8 m/s）显示朝向箭头，停下后保持上次方向。
  与上游的差别：没有照搬 `map_location_tracker.dart` / `current_location_resolver.dart`（它们依赖大量写死的中文提示和取消竞态逻辑）；
  朝向用 GPS 行进方向，不用指南针，所以站着不动时不会转（要指南针需加 `flutter_compass` 依赖，未做）。
  不与 `gps_fix_stream.dart`（轨迹录制）共用订阅，两者各开一条流。全量测试 345 通过、35 失败（同前，改动前就有）。
- 2026-12-23：P3 接入地图界面，P4 完成。`pilgrimage_map_screen.dart`：打开"推荐路线"时改用 `PlanRouteLayer`（有缓存的段沿街道画实线，没有的画虚线直线），
  并监听 `RouteLegCache.instance`；路线按钮下新增"缓存步行路线"按钮，点后先弹确认框（说明坐标会发往 Valhalla 服务），再逐组调用 `cacheGroupRouteLegs`，完成后提示 已缓存 X/Y 段。
  删除旧的 `_routePolylines`。新增 l10n 键 `routeCache*`（zh/zh_Hant/en/ja）。`docs/legal/privacy_policy.html` 中英文各加一条步行路线说明。
  全量测试 343 通过、35 失败（失败项仍是改动前就有的 `anitabi_client_test`、`image_viewer_screen_test`）。
  **P3 剩余**：① 设置页可改 Valhalla 地址（现在写死 `defaultValhallaBaseUrl`）；② 路线只在"单个计划被选中"时显示（沿用原有 `groups` 逻辑）；
  ③ 计划包携带路线段；④ 没有真机/模拟器跑过界面，只过了分析和单元测试。
- 2026-12-23：P3 / P4 底层移植完成（见 3 节「P3 / P4 当前状态与下一步」）。全量测试：308 通过、35 失败；失败的 35 项与本次改动无关，
  仓库根目录 `cur_fail.txt` 已列出同样的 `anitabi_client_test`、`image_viewer_screen_test`，是改动前就有的。
- 2026-12-23：P2 完成（部分）。新增 `lib/camera_reference/composition_guides.dart`（模式枚举、全局 `compositionGuideMode`、
  叠加层、画笔）；`camerawesome_reference_screen.dart` 在单画面和分屏的相机预览上叠加，竖屏顶栏加循环按钮
  （关 → 九宫格 → 九宫格+对角线）；新增 l10n 键 `cameraGuidesTooltip`（zh/zh_Hant/en/ja）；新增 `test/composition_guides_test.dart`。
  **遗留**：① 状态只在内存里，重启后回到「关」，未写入 `AppSettings`；② 横屏右侧栏没有切换按钮（布局用固定坐标，需改 `_LandscapeRightRailLayout`），横屏只显示、不能切换。
  开始 P3。
- 2026-12-23：P1 完成。新增 `lib/records/photo_compare_slider.dart`（图标改用 Material，文案参数化）；
  `visit_record_detail_screen.dart` 加「上下对比 / 滑动对比」切换（默认上下）；新增 l10n 键
  `recordCompareStacked`、`recordCompareSlider`（仅 zh/zh_Hant/en/ja，其余语言回退为中文）；
  新增 `test/photo_compare_slider_test.dart`（3 项通过）。注意：不要对整个 `lib/records` 跑 `dart format`，会改到无关文件。
  开始 P2。
- 2026-12-23：创建本计划书。完成上游对比，列出 P1–P16。开始 P1。
