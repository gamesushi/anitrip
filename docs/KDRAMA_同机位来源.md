# 韩剧同机位资料维护

## 批量配图与同机位复核

先按作品和地点匹配剧照。场次或机位尚未确认时，在 `tools/data/kr_frames.json` 保存 `pending_review`、图源、文件摘要和复核备注。`episode` 是地点库的场次键，`frame_episode` 是图片出处标明的集数，未知时保留空值。待复核图片显示为剧照。不同分店、门牌冲突及仅有同集信息的图片留在采集目录。

地点实景单独存放在 `tools/data/kr_place_photos.json`。同一建筑或园区内的设施需要标明照片主体时，填写 `context_name`。生成器将实景加入 `placePhotos`，用于地图、地点卡片和作品详情，不进入对拍相机或计划参考图。仅本机预览开启时显示这些外部图片。数据覆盖率按地点 slug 去重，剧照优先，只有实景的单列。

## 画面与地点资料

- 同机位图按作品 TMDB 编号、集数和地点 slug 三项绑定。未知集数只匹配同样未标集数的记录。地点标记指向取景区域，实际站位需要结合画面标志物判断。
- 官方介绍说明某场戏在哪里拍摄。只有介绍时，地图和作品详情显示说明与原文入口，用户仍需自选照片才能对拍。
- 作品图库展示普通剧照，不会自动写进计划或相机。已匹配的画面和同一镜头的其他编码从普通地点图库中排除。

## 本机取景图核对

[IDN Times 的《绿豆传》取景专题](https://www.idntimes.com/travel/destination/7-lokasi-syuting-the-tale-of-nokdu-ini-asyik-untuk-wisata-alam-c1c2-01-j75ng-vg9ndr) 同时包含剧照和旅游照片。逐图核对所在段落、图注、剧名、角色和地标，并与韩国原始取景记录对照。不能用文章标题或图片文件名批量配对。两幅图即使来自同一专题，也要分别校验地点、原始行号、画面和裁切区域。原图被替换时，客户端会拒绝显示。网页只链接来源文章。

原记录的集数用来查找场景。同一地点在多集出现时，构图说明应写清楚画面来自哪一集。例如 [《步步惊心：丽》取景专题](https://www.idntimes.com/travel/destination/lokasi-syuting-moon-lovers-scarlet-heart-ryeo-c1c2-01-j75ng-2bmwvh) 中的百济文化园照片出自大结局，地点记录引用的是第 13 集。现场宣传照要单列，例如《请回答 1988》班级合照，已交叉核对[庆州市东部史迹地带介绍](https://gyeongju.go.kr/tour/page.do?chaNo=3276&cmd=2&mnu_uid=4798)和[电视台发布合照的报道](https://www.etoday.co.kr/news/view/1234177)，实际构图在瞻星台前。

[Kversal](https://kversal.com/en/dramas/11320) 按剧集页面、具体场景 UUID 和地址核对。图名必须以该场景的 UUID 开头。同一处取景地可能显示其他作品的图片，例如 [VIP](https://kversal.com/en/dramas/11448) 的清溪川条目曾显示另一部剧的画面，已排除。

[Lynn Journey](https://lynnjourney.com/itsokaytonotbeokay/) 的取景专题和 [The Fangirl Verdict](https://thefangirlverdict.com/2021/12/30/dropped-melancholia/) 的剧评需要逐图复核。图文混排可能跨集，不能直接把前后段落的集数赋给图片。核对角色、场景和可辨认的建筑或环境，保留原始取景记录的集数，另在构图提示中说明镜头集数或特效差异。校验原图摘要及裁切范围后才可用于本机预览。

[DramaCurrent](https://dramacurrent.com/2019/07/31/recap-search-www-episode-3/) 和 [kjtamusings](https://kjtamusings.wordpress.com/) 的分集回顾用于确认具体镜头。地点来自韩国公共取景记录。先核对作品和集数，再比对人物、动作与可见地标。剧情相邻的两张截图可能位于不同地点。仅人物相同、同一场对话或相同品牌都不足以确定地点。此类画面须通过 `recap_matches`、原始数据行、画面区域及原图校验值检查。

[korea.travel.art](https://koreatravelart.wordpress.com/) 和 [LilyToGo](https://lilytogo.com/post-46857628/) 的取景文章包含多格图。只选择经核对的剧中画面，保留原始文章地址、图片 URL、图片校验值、原始像素尺寸及从左上角起算的 `panel` 区域（横坐标、纵坐标、宽、高）。相邻格可能来自另一地点或是作者实拍。同一原图中多个地点的画面必须来自同一作品和文章，且所选区域不得重叠。核对后将 `kr_stills.panel_signature(frame)` 写入 `tools/data/kr_panel_reviews.json` 中对应的 `panel_key(frame)` 项，避免换剧、换图或改变区域后沿用旧结论。

索引生成器把区域和校验值写入 URL 片段。客户端只向原站请求不带片段的 URL，校验通过后在本地提取选中区域。原图变化、坐标越界或校验失败时停止显示。公开网页仅链接原文章。图片参考权限沿用 `KR_LOCATION_PREVIEW`，仅用于本机预览。

[KDramaMap](https://kdramamap.com/) 按作品和取景地收录截图。先核对剧名、韩文地点、地址和画面，再将原取景记录行号、站点地点页、站点门牌和图片路径一起保存。地点页尾号必须与原图目录及文件名前缀一致。四条超长链接的尾号被站点截掉，单独核对完整网址和编号。同一地点可能出现在多集，图源未标集数时只显示“同机位参考”。集数用于选择取景记录，不代表截图来自该集。公园、桥梁等地点的坐标可能是区域中心。

[Travel to Drama](https://traveltodrama.com/vincenzo-filming-locations/)、[FlyHoneyStars](https://www.flyhoneystars.com/2018/11/30/filming-location-encounter-boyfriend/) 和 [Creatrip](https://creatrip.com/en/blog/11627) 按篇核对。先确认文章覆盖的作品，再检查图注、分店地址和截图中的固定标志物。同一篇可能介绍多部剧，同名店铺也可能有多家分店。例如《柔美的细胞小将》的新中洞店和青萝店分别使用靠楼梯的长桌和吧台前的圆桌。Creatrip 图片目录编号须与文章编号相同。[Filme-P](https://filme-p.com/places/116) 逐个核对地点页编号、剧名目录和具体场景文件。

生成索引时传入 `--source-csv data_raw/media_locations.csv` 可验证原始行号对应的剧名、韩文地点和取景说明。[K Village MODULY](https://kasioda.com/drama/korea-search-www-location/) 的文章同时刊登电视台画面和地图照片，只取有电视台标注且能对上店面或场景的原图。该站共用上传目录，按地点核对文章和文件名。以上五个来源另存核对时的原图 SHA-256。将待复核的文件按记录中的 `<image_sha256>.img` 命名，传入 `--article-images out/kr_next/check` 可离线检查文件是否缺失或内容已变。换图后需重新核对构图。

本机原生调试版可预览，签名测试包需显式传入 `--dart-define=KR_LOCATION_PREVIEW=true`。网页和默认发布版不加载这些外部图片。SEO 页面只链接至各来源的地点页或文章。未取得公开分发许可前，勿将测试包用于公开发布或把图片文件加入资源包。

## 官方原文

| 资料 | 核对依据和处理 |
| --- | --- |
| [首尔市政府](https://mediahub.seoul.go.kr/archives/2001308) | 《黑道律师文森佐》的金加广场取景于世运清溪商街。门前合影上可读出商场招牌，按宣传照保存。 |
| [韩国观光公社](https://korean.visitkorea.or.kr/detail/rem_detail.do?con_type=11000&cotid=3e09029e-387a-400d-80f7-a3aa67d093a6) | 《山茶花开时》的店外取景于浦项，室内在金浦布景拍摄。只收录店门口的实景宣传照。 |
| [釜山市报](https://www.busan.go.kr/news/totalnews01/view?dataNo=57128&gugun=Prev) | 《购物王路易》第 8 集，宝水洞书店街。市报确认初吻地点，画面中书摊沿小巷两侧排开。 |
| [全州市旅游网](https://tour.jeonju.go.kr/board/view.jeonju?boardId=BBS_0000022&dataSid=10201&menuCd=DOM_000000101012000000&paging=ok&startPage=7) | 《二十五，二十一》第 2 集的寒碧隧道与相连的林荫路。夜景里两人头发湿着，身后是路灯。 |
| [韩国观光公社](https://chinese.visitkorea.or.kr/svc/contents/contentsView.do?menuSn=219&vcontsId=1660156) | 同剧第 16 集的离别在寒碧隧道，和第 2 集共用地图点。第 10 集戴耳机、听录音的画面对应高城三浦海滩，江陵金津海滩对应堆贝壳。三浦海滩坐标参考 [InfoTravelog](https://infotravelog.com/places/5881)。 |
| [韩国海洋水产部](https://www.mof.go.kr/doc/ko/selectDoc.do?bbsSeq=17&docSeq=28016&menuSeq=381) | 《男朋友》沙川津海滩玩沙场景。第 9 集独坐长椅的照片缺少可以定位到这里的证据，暂不绑定。 |
| [仁川广域市](https://www.incheon.go.kr/goodmorning/GOOD010301/view?nttNo=2042184) · [仁川旅游网](https://itour.incheon.go.kr/thmtour/rcmdtour/detail.do?cotId=ITA21121416012008332) · [松岛拍摄地](https://itour.incheon.go.kr/thmtour/thmtour/detail.do?cotId=ITA21121416074516670) | 《学校 2015》松岛中央公园、《太阳的后裔》G 塔和酒店、《梨泰院 Class》告白场景。提供原文，不把景区照片当作剧照。 |
| [京畿道新闻](https://gnews.gg.go.kr/news/news_detail.do?number=201602251542371143C049&s_code=) | 《Remember》第 20 集有带图注的场景对照。现有取景库没有对应剧目，保留作后续线索，不借给同地点的其他剧。 |

官方文章和图片可用性分别核对。应用链接到官方文章，图集保存 TMDB 图片路径，不打包政府网站或制片方的图片文件。

## 分集与机位核对

- 通过 [TMDB 分集图片接口](https://developer.themoviedb.org/reference/tv-episode-images)按[批量请求规则](https://developer.themoviedb.org/docs/append-to-response)获取分集封面以外的图片。每部作品缓存到 `out/kr_stills/<编号>.episodes.json`。缺失的响应会重试，明确的空列表会缓存。排除片头字卡、重复路径和本集封面后写入 `episodeStills`。只有人工确认过的文件才进入 `frames`。
- 核对时记录场景细节。例如[江村铁路公园的隧道](https://www.kwnews.co.kr/article/202103251272265)对照拱洞和灯光，坡州智慧之林对照[用手机照亮书页的情节](https://www.cinematheque.co.kr/travel/36028)。益山监狱摄影棚在《W》第 4 集和《精神变态日记》第 13 集分别绑定不同机位。

- [韩国文化信息院取景表](https://www.data.go.kr/data/15111405/fileData.do)提供地点、坐标与场景文字。导入时兼容 `회` 和 `화`。已有线上记录缺集数时，只有同剧同地点唯一、原文明确指向单集且未绑定未分集画面时才补录。已有的明确集数优先。分集缩略图仍需另行核对。
- 同一行提及多集时，保留原记录。新增画面需标记 `extra`、`base_episode`，并检查原文包含新增集数。例如[中央高中校友会的校服剧照](https://gyewoo.org/bbs/board.php?bo_table=site_014&wr_id=5)对应《因为初恋是第一次》第 1 集回忆，原有第 3 集保留独立记录。
- 记录只写集数范围时，`base_episode` 可以为 `null`。例如《爱情雨》的第 6671 行写着「2~3화」，第 2 集画面里两人一前一后过桥，右侧的人背着吉他。[荣州市政府](https://www.yeongju.go.kr/inews/page.do?art_uid=8979&cmd=2&mnu_uid=10399&srchCode=110)确认拍摄地点，[韩国观光公社](https://chinese.visitkorea.or.kr/svc/contents/contentsView.do?vcontsId=83113)提供水岛村中文名。只有单独核对过的第 2 集可用这张图。校验和导出时按原始记录查找取景说明。
- 《花样男子》第 3 集的室内舞会取景于[乐天世界酒店翡翠厅](https://www.cinematheque.co.kr/travel/36093)。同一段剧情还用到南海度假村的泳池，两个地点分别审核。
- 取景地与后来复建的参观点须分开。例如[釜山摄制团队访谈](https://cine21.com/news/view/?mag_id=106430)说明《三流之路》的屋顶原景在民宅，虎川文化平台是复建场景。没有证据支持将屋顶镜头绑定到该平台。
- 实地宣传照标记 `promotional: true`，构图说明标明宣传照。不同编码的同一张图放在 `aliases`，避免重复使用。

## 刷新与检查

1. 在 `tools/data/kr_frames.json` 记录画面、来源、构图提示。数据门户记录保存原始表第一列的编号。核对同集其他地点、反打角度、服装和建筑，不能仅凭集数认定机位。
2. 在 `tools/data/kr_location_guides.json` 记录官方图文。新增场景用 `extra`，沿用地点时复用原有 slug。新地点需提供韩文名、地址、坐标和坐标来源。线上出现相同记录后优先采用线上数据。中文显示名在 `tools/data/place_names_zh.json` 维护。
3. 从项目根目录运行下列命令。脚本只读公开取景数据，写入本地索引。已有本地快照和图片路径缓存时可追加 `--fixture <快照路径> --resume`。需要重新核对上游换图时去掉 `--resume`。

```sh
python3 tools/kr_stills.py --audit out/kr_gov/coverage.csv
python3 -m unittest discover -s tools -p 'test_*.py'
flutter test --no-pub
```

脚本写出三份表。`coverage.csv` 按场景列出原文、集数依据、核对来源和同机位原图。`coverage_locations.csv` 按地点标识去重，单列仅有宣传照的地点，并区分待核对画面和缺少分集记录。

`coverage_conflicts.csv` 按同剧的地点对列出待查线索。两处共用地址，或者异址但一段较长的取景说明完整出现在另一段开头时，若至少有一处缺图，就需要检查。地址相同可能只是同楼，说明重复可能是误录。例如《二十五，二十一》第 9 集看彩虹的说明同时出现在春川大桥和金裕贞旧站，[当地报道](https://kwnews.co.kr/article/202203241524980) 证实该镜头在春川大桥。脚本不会自动合并、复制图片或改变覆盖统计。打包前检查同一取景地不同集数能分别打开图片、分别写入计划。
