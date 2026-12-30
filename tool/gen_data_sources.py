#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""生成「数据来源与版权」页。内容只在这里改，然后运行本脚本：
  python3 tool/gen_data_sources.py
会写出：
  lib/settings/data_sources_text.dart   应用内显示（Markdown）
  docs/legal/data_sources.html          公开网页（GitHub Pages）
"""
import html
import pathlib
import re

ROOT = pathlib.Path(__file__).resolve().parent.parent
UPDATED = "2026-12-27"
SUPPORT_MAIL = "bilyhurington@gmail.com"

# 内容用最小的 Markdown：# 标题、## 小标题、- 列表、空行分段、[文字](链接)、**粗体**
ZH = f"""# 数据来源与版权

本页说明 AniTrip 用到的数据从哪里来、图片怎么处理、如何联系我们删除内容。

## 一、作品与剧照

- 韩剧的名称、简介、首播日期、演员、海报和剧照来自 [TMDB](https://www.themoviedb.org)。
- **本产品使用 TMDB API，但未经 TMDB 认可或认证。**
- 动漫作品信息来自 [Bangumi](https://bgm.tv)。

## 二、取景地信息

- 动漫圣地点位来自 [anitabi](https://anitabi.cn) 的公开数据。
- 韩剧取景地参考：韩国文化信息院「媒体内容影像拍摄地数据」（[公共数据门户](https://www.data.go.kr/data/15111405/fileData.do)，使用不受限制），以及韩国政府、旅游机构和媒体的公开报道。
- 部分场景附有政府或旅游机构的原文链接。链接用于核对剧情和地点，剧照来源单独标注。三浦海滩的位置参考[韩国观光公社](https://chinese.visitkorea.or.kr/svc/contents/contentsView.do?menuSn=219&vcontsId=1660156)和 [InfoTravelog](https://infotravelog.com/places/5881)。
- 地址和经纬度是事实信息，与照片、剧照这类受版权保护的内容分开管理。

## 三、地图

- 底图来自 [OpenStreetMap](https://www.openstreetmap.org/copyright) 贡献者、[OpenFreeMap](https://openfreemap.org) 和 [CARTO](https://carto.com/attributions)。
- NAVER 地图、Kakao 地图、Google 地图只用来打开导航：应用把地点的坐标和名称交给你选的地图应用，不复制它们的地图内容。

## 四、图片

- 每张图片都记录来源、版权方和许可方式。来源不明或没有获得许可的图片不会显示。
- 取景地参考图按作品、地点和画面特征逐张匹配。本机测试版另含 [KDramaMap](https://kdramamap.com/)、[Travel to Drama](https://traveltodrama.com/)、[Filme-P](https://filme-p.com/)、[korea.travel.art](https://koreatravelart.wordpress.com/)、[Kversal](https://kversal.com/)、[Lynn Journey](https://lynnjourney.com/)、[IDN Times](https://www.idntimes.com/)、[The Fangirl Verdict](https://thefangirlverdict.com/)、[DramaCurrent](https://dramacurrent.com/)、[kjtamusings](https://kjtamusings.wordpress.com/)、[LilyToGo](https://lilytogo.com/)、[Creatrip](https://creatrip.com/)、[K Village MODULY](https://kasioda.com/)、[FlyHoneyStars](https://www.flyhoneystars.com/filming-locations/) 的取景参考。地点旁的集数来自取景记录，图片可能来自同剧在此拍摄的其他集数。地图标记表示取景地范围，具体机位需到现场对照。部分作品使用 [TVmaze](https://www.tvmaze.com) 的背景图，接口数据遵循 [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/)。
- 少数剧集使用 YouTube 官方频道的片段预览图：[MBC 옛드](https://www.youtube.com/watch?v=y3O4p0JhNDI)、[MBCdrama](https://www.youtube.com/watch?v=dA7FoLCtPFo)、[KBS WORLD TV 第 1 集](https://www.youtube.com/watch?v=IUswch2m58c)和[第 5 集](https://www.youtube.com/watch?v=8XgPwAHJw_U)、[CJ ENM](https://www.youtube.com/watch?v=HHIobkNPJGg)。
- 图片版权归原作者或权利人所有。

## 五、用户上传的内容

- 你上传的照片，版权仍然属于你；上传即表示你允许本应用展示它。
- 请只上传你自己拍的照片。发现侵权内容，请按下面的方式联系我们。

## 六、删除请求

如果你是权利人，认为本应用里的某张图片或某条信息侵犯了你的权利，请发邮件到 [{SUPPORT_MAIL}](mailto:{SUPPORT_MAIL})，写明内容所在位置、你是权利人的说明和联系方式。我们会尽快核实并下架。
"""

EN = f"""# Data Sources & Copyright

This page explains where AniTrip's data comes from, how images are handled, and how to ask us to remove content.

## 1. Titles and posters

- Korean drama titles, synopses, first air dates, cast, posters and stills come from [TMDB](https://www.themoviedb.org).
- **This product uses the TMDB API but is not endorsed or certified by TMDB.**
- Anime information comes from [Bangumi](https://bgm.tv).

## 2. Filming locations

- Anime spots come from the public data of [anitabi](https://anitabi.cn).
- Korean drama locations reference the Korea Culture Information Service dataset "Media content filming locations" ([Public Data Portal](https://www.data.go.kr/data/15111405/fileData.do), unrestricted use) and public reports from Korean government bodies, tourism agencies and media.
- Some scenes link to government and tourism guides documenting the filming location. Image credits are shown separately. Sampo Beach location sources include [VisitKorea](https://english.visitkorea.or.kr/svc/contents/contentsView.do?menuSn=219&vcontsId=1660160) and [InfoTravelog](https://infotravelog.com/places/5881).
- Addresses and coordinates are facts. They are managed separately from photos and stills, which are protected by copyright.

## 3. Maps

- Base maps come from [OpenStreetMap](https://www.openstreetmap.org/copyright) contributors, [OpenFreeMap](https://openfreemap.org) and [CARTO](https://carto.com/attributions).
- NAVER Map, Kakao Map and Google Maps are used only to open navigation. The app passes a place's coordinates and name to the map app you choose. It does not copy their map content.

## 4. Images

- Every image records its source, copyright owner and license. Images with an unknown source or no permission are not shown.
- Location references are reviewed by series, location and visible landmarks. Local test builds also reference [KDramaMap](https://kdramamap.com/), [Travel to Drama](https://traveltodrama.com/), [Filme-P](https://filme-p.com/), [korea.travel.art](https://koreatravelart.wordpress.com/), [Kversal](https://kversal.com/), [Lynn Journey](https://lynnjourney.com/), [IDN Times](https://www.idntimes.com/), [The Fangirl Verdict](https://thefangirlverdict.com/), [DramaCurrent](https://dramacurrent.com/), [kjtamusings](https://kjtamusings.wordpress.com/), [LilyToGo](https://lilytogo.com/), [Creatrip](https://creatrip.com/), [K Village MODULY](https://kasioda.com/), and [FlyHoneyStars](https://www.flyhoneystars.com/filming-locations/). Episode labels refer to the location record. A reference may show another episode filmed there. Pins mark the filming area. Align the frame on site. Some series use background images from [TVmaze](https://www.tvmaze.com). TVmaze API data is available under [CC BY-SA](https://creativecommons.org/licenses/by-sa/4.0/).
- Some previews come from official YouTube channels [MBC 옛드](https://www.youtube.com/watch?v=y3O4p0JhNDI), [MBCdrama](https://www.youtube.com/watch?v=dA7FoLCtPFo), [KBS WORLD TV episode 1](https://www.youtube.com/watch?v=IUswch2m58c) and [episode 5](https://www.youtube.com/watch?v=8XgPwAHJw_U), and [CJ ENM](https://www.youtube.com/watch?v=HHIobkNPJGg).
- Image copyright belongs to the original authors or rights holders.

## 5. Content you upload

- You keep the copyright of photos you upload. By uploading, you allow the app to display them.
- Upload only photos you took yourself. If you find infringing content, contact us as described below.

## 6. Removal requests

If you are a rights holder and believe an image or information in the app infringes your rights, email [{SUPPORT_MAIL}](mailto:{SUPPORT_MAIL}) with where it appears, a statement that you are the rights holder, and your contact details. We will check it and take it down promptly.
"""


def dart_string(text):
    return "'''\n" + text.replace("\\", "\\\\").replace("$", "\\$").replace("'''", "\\'\\'\\'") + "'''"


def inline(text):
    out = html.escape(text)
    out = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", out)
    out = re.sub(r"\[(.+?)\]\((.+?)\)", r'<a href="\2">\1</a>', out)
    return out


def to_html(md):
    out, in_list = [], False
    for line in md.strip().splitlines():
        if line.startswith("- "):
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{inline(line[2:])}</li>")
            continue
        if in_list:
            out.append("</ul>")
            in_list = False
        if line.startswith("## "):
            out.append(f"<h2>{inline(line[3:])}</h2>")
        elif line.startswith("# "):
            out.append(f"<h1>{inline(line[2:])}</h1>")
        elif line.strip():
            out.append(f"<p>{inline(line)}</p>")
    if in_list:
        out.append("</ul>")
    return "\n    ".join(out)


DART = f"""// 自动生成，不要手改：改 tool/gen_data_sources.py 再运行它。
// 「数据来源与版权」页的内容（应用内显示的 Markdown）。

class DataSourcesText {{
  const DataSourcesText._();

  static const updated = '{UPDATED}';

  static const zh = {dart_string(ZH)};

  static const en = {dart_string(EN)};
}}
"""

HTML = f"""<!DOCTYPE html>
<!--
  MAINTAIN-ME: generated by tool/gen_data_sources.py — edit the script, not this file.
-->
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>anitrip — Data Sources &amp; Copyright</title>
<style>
  :root {{ --bg:#fff; --fg:#1d1d1f; --muted:#6e6e73; --accent:#ff7eb6; --line:#e5e5ea; }}
  * {{ box-sizing:border-box; }}
  body {{ margin:0; font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"Helvetica Neue",Arial,"PingFang SC","Microsoft YaHei",sans-serif; color:var(--fg); background:var(--bg); line-height:1.7; }}
  .wrap {{ max-width:760px; margin:0 auto; padding:48px 24px 80px; }}
  .langswitch {{ display:flex; gap:8px; justify-content:flex-end; margin-bottom:8px; }}
  .langswitch button {{ border:1px solid var(--line); background:#fff; color:var(--muted); border-radius:999px; padding:4px 14px; font-size:13px; cursor:pointer; }}
  .langswitch button.active {{ background:var(--accent); border-color:var(--accent); color:#fff; font-weight:700; }}
  h1 {{ font-size:28px; margin:0 0 4px; }}
  h2 {{ font-size:20px; margin:40px 0 12px; border-left:4px solid var(--accent); padding-left:12px; }}
  a {{ color:var(--accent); text-decoration:none; }}
  a:hover {{ text-decoration:underline; }}
  footer {{ margin-top:56px; padding-top:20px; border-top:1px solid var(--line); color:var(--muted); font-size:13px; }}
  [hidden] {{ display:none !important; }}
</style>
</head>
<body>
<div class="wrap">
  <div class="langswitch">
    <button id="btn-en" class="active" onclick="setLang('en')">EN</button>
    <button id="btn-zh" onclick="setLang('zh')">中文</button>
  </div>
  <div class="lang lang-en">
    {to_html(EN)}
  </div>
  <div class="lang lang-zh" hidden>
    {to_html(ZH)}
  </div>
  <footer>Last updated: {UPDATED}</footer>
</div>
<script>
  function setLang(l) {{
    document.querySelectorAll('.lang').forEach(function (el) {{ el.hidden = true; }});
    document.querySelector('.lang-' + l).hidden = false;
    document.getElementById('btn-en').classList.toggle('active', l === 'en');
    document.getElementById('btn-zh').classList.toggle('active', l === 'zh');
    document.documentElement.lang = (l === 'zh') ? 'zh' : 'en';
  }}
  if ((navigator.language || '').toLowerCase().indexOf('zh') === 0) setLang('zh');
</script>
</body>
</html>
"""

(ROOT / "lib/settings/data_sources_text.dart").write_text(DART, encoding="utf-8")
(ROOT / "docs/legal/data_sources.html").write_text(HTML, encoding="utf-8")
print("ok")
