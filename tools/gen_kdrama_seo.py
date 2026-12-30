#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
韩剧板块的静态 SEO 页面：作品页、地点页、列表页、sitemap.xml、robots.txt，带结构化数据（JSON-LD）。

为什么要静态页：应用是 Flutter 网页版，搜索引擎看不到里面的内容。这些页面是普通 HTML，
内容和 App 里同一份数据，页面上有"在 App 中打开"的链接。

数据：只读 Supabase 的公开数据（匿名密钥）。数据库规则保证只会返回"已核实"的场景和地点、
"已获许可"的图片，所以这里不可能把待核实的内容发布出去。

用法：
  SUPABASE_URL=https://xxx.supabase.co SUPABASE_ANON_KEY=... \
      python3 tools/gen_kdrama_seo.py --out build/web
  python3 tools/gen_kdrama_seo.py --fixture data.json --out out/seo     # 离线，用本地 JSON

没有密钥也没有 fixture 时，只生成 robots.txt、sitemap.xml 和 /k-drama/ 首页（不含作品）。
"""
import argparse
import datetime
import html
import json
import os
import urllib.parse
import urllib.request
from pathlib import Path

from kr_location_guides import add_scenes, apply_episode_index, read_guides, scene_supplements

SITE = "https://anitrip.pages.dev"
STILL_INDEX = Path(__file__).resolve().parents[1] / "assets" / "kr_stills.json"
TMDB_IMG = "https://image.tmdb.org/t/p"
TMDB_NOTE = "作品信息和海报来自 TMDB。本站使用 TMDB API，但未经 TMDB 认可或认证。"
TMDB_NOTE_EN = "Series data and posters are from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB."
DATA_SOURCES_URL = "https://gamesushi.github.io/anitrip/data_sources.html"


def esc(value):
    return html.escape(str(value or ""), quote=True)


def jsonld(obj):
    """JSON-LD 放进 <script>：把 < 转义，防止 </script> 提前结束。"""
    text = json.dumps(obj, ensure_ascii=False, indent=2)
    return text.replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")


PAGE = 1000  # Supabase 单次最多返回 1000 行，要分页


def fetch_rest(base, key, table, params):
    """分页读完一张表。params 里的 order 必须能唯一排序，否则翻页会漏行或重复。"""
    rows, offset = [], 0
    while True:
        page_params = {**params, "limit": PAGE, "offset": offset}
        url = f"{base.rstrip('/')}/rest/v1/{table}?" + urllib.parse.urlencode(page_params)
        req = urllib.request.Request(url, headers={"apikey": key, "Authorization": f"Bearer {key}"})
        with urllib.request.urlopen(req, timeout=60) as res:
            batch = json.loads(res.read().decode("utf-8"))
        rows.extend(batch)
        if len(batch) < PAGE:
            return rows
        offset += PAGE


def load_remote(base, key):
    scenes = fetch_rest(
        base, key, "drama_scenes",
        {
            "select": "episode_number,scene_title,scene_description,"
            "kr_locations(id,slug,name,name_ko,name_en,address,address_ko,latitude,longitude,region,city,category,description),"
            "dramas(tmdb_id,slug,title,original_title,translated_title,overview,poster_path,first_air_date,updated_at)",
            "order": "id.asc",
        },
    )
    media = fetch_rest(
        base, key, "location_media",
        {
            "select": "image_url,source_name,source_url,copyright_owner,license_type,attribution,kr_locations(slug)",
            "order": "id.asc",
        },
    )
    return {"scenes": scenes, "media": media}


# ---- 整理 --------------------------------------------------------------------


def scene_image(entry, episode, slug):
    key = f"{episode if episode is not None else '-'}:{slug}"
    frame = entry.get("frames", {}).get(key)
    if not frame:
        return None
    if frame.get("locationPage"):
        return frame["path"], "取景地剧照", frame["locationPage"]
    return frame["path"], f"第 {episode} 集画面" if episode is not None else "同机位参考"


def organize(data):
    """把场景行整理成 dramas / locations 两张表（按 slug）。"""
    index = json.loads(STILL_INDEX.read_text(encoding="utf-8"))
    dramas, locations = {}, {}
    names = json.loads((Path(__file__).with_name("data") / "place_names_zh.json").read_text(encoding="utf-8"))
    rows = list(apply_episode_index(data.get("scenes") or [], index))
    # An incomplete SEO fixture may omit a source scene.
    present = {((r.get("dramas") or {}).get("tmdb_id"), r.get("episode_number"),
                (r.get("kr_locations") or {}).get("slug")) for r in rows}
    extras = [f for f in scene_supplements() if (f["tmdb"], f["base_episode"], f["slug"]) in present]
    for row in add_scenes(rows, read_guides() + extras):
        d, loc = row.get("dramas"), row.get("kr_locations")
        if not isinstance(d, dict) or not isinstance(loc, dict) or not d.get("slug") or not loc.get("slug"):
            continue
        if loc.get("name") == loc.get("name_ko") and loc.get("name") in names:
            loc = dict(loc, name=names[loc["name"]])
        dr = dramas.setdefault(d["slug"], {**d, "spots": []})
        entry = index.get(str(d.get("tmdb_id")), {})
        if not dr.get("poster_path"):
            dr["poster_path"] = entry.get("poster")
        lo = locations.setdefault(loc["slug"], {**loc, "dramas": [], "media": []})
        ep = row.get("episode_number")
        key = f"{ep if ep is not None else '-'}:{loc['slug']}"
        scene = {
            "guide": entry.get("guides", {}).get(key),
            "episode": row.get("episode_number"),
            "image": scene_image(entry, row.get("episode_number"), loc["slug"]),
            "title": row.get("scene_title") or "",
            "description": row.get("scene_description") or "",
        }
        dr["spots"].append({"loc": lo, **scene})
        if all(x["slug"] != dr["slug"] for x in lo["dramas"]):
            lo["dramas"].append(dr)
    # 页面里的场景按集数排（没有集数的放最后）
    for dr in dramas.values():
        dr["spots"].sort(key=lambda sp: (sp["episode"] is None, sp["episode"] or 0, sp["loc"]["name"]))
    for m in data.get("media") or []:
        slug = ((m.get("kr_locations") or {}).get("slug"))
        if slug in locations and m.get("image_url") and m.get("license_type") and m.get("source_name"):
            locations[slug]["media"].append(m)
    return dramas, locations


# ---- 页面 --------------------------------------------------------------------

STYLE = """
  body{margin:0;font-family:-apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,"PingFang SC","Microsoft YaHei",sans-serif;color:#1d1d1f;line-height:1.7}
  .wrap{max-width:760px;margin:0 auto;padding:32px 20px 64px}
  h1{font-size:26px;margin:0 0 4px} h2{font-size:18px;margin:28px 0 8px;border-left:4px solid #ff7eb6;padding-left:10px}
  a{color:#d6337f;text-decoration:none} a:hover{text-decoration:underline}
  .muted{color:#6e6e73;font-size:14px} .poster{float:right;margin:0 0 12px 16px;border-radius:8px}
  .cta{display:inline-block;margin:12px 0;padding:8px 16px;background:#ff7eb6;color:#fff;border-radius:999px;font-weight:700}
  footer{margin-top:40px;padding-top:16px;border-top:1px solid #e5e5ea;color:#6e6e73;font-size:12px}
  nav{font-size:14px;margin-bottom:12px}
  .scenes{padding:0;list-style:none;clear:both}
  .scenes li div>a{display:block;font-weight:600}
  .scenes li{display:flex;align-items:center;gap:12px;margin-bottom:16px;overflow-wrap:anywhere}
  .still{position:relative;flex:0 0 min(32%,144px);border-radius:8px;overflow:hidden;background:#eef1f4}
  .still img{width:100%;aspect-ratio:16/9;object-fit:contain;display:block}
  .still img.cover{object-fit:contain}
  .still span{position:absolute;bottom:0;left:0;color:white;background:#000a;font-size:11px;padding:1px 5px}
  .poster{max-width:34%} figure img{max-width:100%;height:auto}
"""


def page(title, description, canonical, body, ld, image=None):
    og_image = f'<meta property="og:image" content="{esc(image)}">' if image else ""
    return f"""<!DOCTYPE html>
<html lang="zh">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{esc(title)}</title>
<meta name="description" content="{esc(description)}">
<link rel="canonical" href="{esc(canonical)}">
<meta property="og:type" content="website">
<meta property="og:title" content="{esc(title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:url" content="{esc(canonical)}">
<meta property="og:site_name" content="AniTrip">
{og_image}
<meta name="twitter:card" content="summary_large_image">
<style>{STYLE}</style>
<script type="application/ld+json">
{jsonld(ld)}
</script>
</head>
<body>
<div class="wrap">
<nav><a href="{SITE}/">AniTrip</a> › <a href="{SITE}/k-drama/">K-Drama 圣地巡礼</a></nav>
{body}
<footer>
<p>{esc(TMDB_NOTE)}<br>{esc(TMDB_NOTE_EN)}</p>
<p><a href="{DATA_SOURCES_URL}">数据来源与版权 / Data Sources &amp; Copyright</a></p>
</footer>
</div>
</body>
</html>
"""


def drama_url(slug):
    return f"{SITE}/k-drama/title/{urllib.parse.quote(slug)}/"


def location_url(slug):
    return f"{SITE}/k-drama/location/{urllib.parse.quote(slug)}/"


def names_of(d):
    seen, out = set(), []
    for n in (d.get("translated_title"), d.get("title"), d.get("original_title")):
        if n and n not in seen:
            seen.add(n)
            out.append(n)
    return out


def poster_url(d, size="w500"):
    return f"{TMDB_IMG}/{size}{d['poster_path']}" if d.get("poster_path") else None


def still_html(scene, title):
    if not scene.get("image"):
        return ""
    if len(scene["image"]) == 3:
        _, label, page = scene["image"]
        credit = {
            "kdramamap.com": "KDramaMap",
            "traveltodrama.com": "Travel to Drama",
            "filme-p.com": "Filme-P",
            "koreatravelart.wordpress.com": "korea.travel.art",
            "kjtamusings.wordpress.com": "kjtamusings",
            "kversal.com": "Kversal",
            "lynnjourney.com": "Lynn Journey",
            "thefangirlverdict.com": "The Fangirl Verdict",
            "www.idntimes.com": "IDN Times",
            "dramacurrent.com": "DramaCurrent",
            "lilytogo.com": "LilyToGo",
            "creatrip.com": "Creatrip",
            "kasioda.com": "K Village MODULY",
            "www.flyhoneystars.com": "FlyHoneyStars",
        }.get(urllib.parse.urlsplit(page).hostname)
        if not credit:
            return ""
        return f'<a href="{esc(page)}" rel="noreferrer">{credit} · {esc(label)} ↗</a>'
    path, label = scene["image"]
    maze = path.startswith("https://static.tvmaze.com/")
    video = path.startswith("https://i.ytimg.com/vi/")
    original = path if maze else f"{TMDB_IMG}/original{path}"
    if video:
        original = "https://www.youtube.com/watch?v=" + path.split("/")[4]
    size = "w342" if label == "海报" else "w300"
    thumb = path if maze or video else f"{TMDB_IMG}/{size}{path}"
    css = ' class="cover"' if label == "海报" else ""
    return (
        f'<a class="still" href="{esc(original)}">'
        f'<img{css} loading="lazy" src="{esc(thumb)}?anitrip=page" alt="{esc(title)} · {esc(label)}">'
        f'<span>{esc(label)}</span></a>'
    )


def guide_html(scene):
    guide = scene.get("guide")
    if not guide:
        return ""
    return (f'<br>{esc(guide["zh"])} '
            f'<a href="{esc(guide.get("urlZh") or guide["url"])}">{esc(guide["publisher"][0])} ↗</a>')


def place_count(drama):
    return len({s["loc"]["slug"] for s in drama["spots"]})


def scene_list(rows):
    note = ""
    if any('class="still"' in row for row in rows):
        sources = []
        if any("image.tmdb.org" in row for row in rows):
            sources.append("TMDB")
        if any("i.ytimg.com" in row for row in rows):
            sources.append("YouTube")
        if any("static.tvmaze.com" in row for row in rows):
            sources.append('<a href="https://www.tvmaze.com/">TVmaze</a>')
        note = f'<p class="muted">{" · ".join(sources)} · 点击剧照查看原图，按画面中的地标对齐构图。</p>'
    return note + '<ul class="scenes">' + "".join(rows) + '</ul>'


def render_drama(d):
    names = names_of(d)
    title = f"{names[0]} 取景地 · 圣地巡礼 | AniTrip"
    year = (d.get("first_air_date") or "")[:4]
    desc = f"{' / '.join(names)}{'（' + year + '）' if year else ''}的取景地：共 {place_count(d)} 处已核实地点。"
    spots = []
    for s in d["spots"]:
        loc = s["loc"]
        info = [
            f"第 {s['episode']} 集" if s["episode"] else "",
            loc.get("name_ko") if loc.get("name_ko") != loc["name"] else "",
            loc.get("region"),
        ]
        spots.append(
            f'<li>{still_html(s, names[0])}<div><a href="{esc(location_url(loc["slug"]))}">{esc(loc["name"])}</a>'
            f'<span class="muted">{esc(" · ".join(filter(None, info)))}</span>{guide_html(s)}</div></li>'
        )
    poster = poster_url(d)
    body = f"""
{f'<img class="poster" src="{esc(poster)}?anitrip=page" alt="{esc(names[0])}" width="180" loading="lazy">' if poster else ''}
<h1>{esc(names[0])}</h1>
<p class="muted">{esc(' / '.join(names[1:]))}{' · ' + esc(year) if year else ''}</p>
<p>{esc(d.get('overview'))}</p>
<a class="cta" href="{SITE}/">在 App 里查看地图和路线</a>
<h2>取景地（{place_count(d)}）</h2>
{scene_list(spots)}
"""
    ld = {
        "@context": "https://schema.org",
        "@graph": [
            {
                "@type": "TVSeries",
                "name": names[0],
                "alternateName": names[1:],
                "url": drama_url(d["slug"]),
                "inLanguage": "ko",
                "countryOfOrigin": {"@type": "Country", "name": "KR"},
                **({"datePublished": d["first_air_date"]} if d.get("first_air_date") else {}),
                **({"description": d["overview"]} if d.get("overview") else {}),
                **({"image": poster} if poster else {}),
            },
            {
                "@type": "ItemList",
                "name": f"{names[0]} 取景地",
                "numberOfItems": len(d["spots"]),
                "itemListElement": [
                    {"@type": "ListItem", "position": i + 1, "url": location_url(s["loc"]["slug"]),
                     "name": s["loc"]["name"]}
                    for i, s in enumerate(d["spots"])
                ],
            },
            breadcrumb([("AniTrip", SITE + "/"), ("K-Drama", SITE + "/k-drama/"), (names[0], drama_url(d["slug"]))]),
        ],
    }
    return page(title, desc, drama_url(d["slug"]), body, ld, poster)


def breadcrumb(items):
    return {
        "@type": "BreadcrumbList",
        "itemListElement": [
            {"@type": "ListItem", "position": i + 1, "name": n, "item": u} for i, (n, u) in enumerate(items)
        ],
    }


def render_location(loc):
    title = f"{loc['name']} · 韩剧取景地 | AniTrip"
    dramas = [names_of(d)[0] for d in loc["dramas"]]
    desc = f"{loc['name']}（{loc.get('name_ko') or ''}）{loc.get('address_ko') or ''}。出现在：{'、'.join(dramas)}。"
    lat, lng = loc["latitude"], loc["longitude"]
    name_for_nav = urllib.parse.quote(loc.get("name_ko") or loc["name"])
    nav = [
        ("NAVER 地图", f"https://map.naver.com/p/search/{name_for_nav}?c={lng:.6f},{lat:.6f},17,0,0,0,dh"),
        ("Kakao 地图", f"https://map.kakao.com/link/map/{name_for_nav},{lat:.6f},{lng:.6f}"),
        ("Google 地图", f"https://www.google.com/maps/search/?api=1&query={lat:.6f},{lng:.6f}"),
    ]
    media = loc["media"][0] if loc["media"] else None
    credit = ""
    if media:
        credit = (
            f'<figure><img src="{esc(media["image_url"])}" alt="{esc(loc["name"])}" width="640" loading="lazy">'
            f'<figcaption class="muted">{esc(media.get("attribution") or media["source_name"])}'
            f' · {esc(media["license_type"])}'
            f'{" · " + esc(media.get("copyright_owner")) if media.get("copyright_owner") else ""}</figcaption></figure>'
        )
    scenes = []
    for d in loc["dramas"]:
        for s in d["spots"]:
            if s["loc"]["slug"] == loc["slug"]:
                ep = f"第 {s['episode']} 集" if s["episode"] else ""
                scenes.append(
                    f'<li>{still_html(s, names_of(d)[0])}<div><a href="{esc(drama_url(d["slug"]))}">{esc(names_of(d)[0])}</a> '
                    f'<span class="muted">{esc(ep)} {esc(s["description"])}</span>{guide_html(s)}</div></li>'
                )
    body = f"""
<h1>{esc(loc['name'])}</h1>
<p class="muted">{esc(' · '.join(x for x in [loc.get('name_ko'), loc.get('name_en')] if x))}</p>
<p>{esc(loc.get('address_ko') or loc.get('address'))}<br>
<span class="muted">{esc(loc.get('region') or '')} {esc(loc.get('city') or '')} · {lat:.5f}, {lng:.5f}</span></p>
{credit}
<h2>出现在这些剧里</h2>
{scene_list(scenes)}
<h2>导航</h2>
<p>{' · '.join(f'<a href="{esc(u)}" rel="nofollow noopener">{esc(n)}</a>' for n, u in nav)}</p>
<a class="cta" href="{SITE}/">在 App 里加入巡礼路线</a>
"""
    ld = {
        "@context": "https://schema.org",
        "@graph": [
            {
                "@type": "TouristAttraction",
                "name": loc["name"],
                "alternateName": [x for x in [loc.get("name_ko"), loc.get("name_en")] if x],
                "url": location_url(loc["slug"]),
                "geo": {"@type": "GeoCoordinates", "latitude": lat, "longitude": lng},
                "address": {
                    "@type": "PostalAddress",
                    "streetAddress": loc.get("address_ko") or loc.get("address") or "",
                    "addressRegion": loc.get("region") or "",
                    "addressLocality": loc.get("city") or "",
                    "addressCountry": "KR",
                },
                **({"image": media["image_url"]} if media else {}),
                "subjectOf": [{"@type": "TVSeries", "name": names_of(d)[0], "url": drama_url(d["slug"])} for d in loc["dramas"]],
            },
            breadcrumb([("AniTrip", SITE + "/"), ("K-Drama", SITE + "/k-drama/"), (loc["name"], location_url(loc["slug"]))]),
        ],
    }
    return page(title, desc, location_url(loc["slug"]), body, ld, media["image_url"] if media else None)


def render_index(dramas):
    items = "".join(
        f'<li><a href="{esc(drama_url(d["slug"]))}">{esc(names_of(d)[0])}</a>'
        f' <span class="muted">{esc((d.get("first_air_date") or "")[:4])} · {place_count(d)} 处</span></li>'
        for d in sorted(dramas.values(), key=lambda x: names_of(x)[0])
    )
    body = f"""
<h1>K-Drama 圣地巡礼</h1>
<p>走进你喜欢的韩剧里的那些地方。每个取景地都有来源，并经过人工核实。</p>
<a class="cta" href="{SITE}/">打开 App</a>
{f'<h2>已收录的韩剧</h2><ul>{items}</ul>' if items else '<p class="muted">取景地正在逐个核实，核实过的会陆续上线。</p>'}
"""
    ld = {
        "@context": "https://schema.org",
        "@graph": [
            {"@type": "CollectionPage", "name": "K-Drama 圣地巡礼", "url": SITE + "/k-drama/", "inLanguage": "zh"},
            breadcrumb([("AniTrip", SITE + "/"), ("K-Drama", SITE + "/k-drama/")]),
        ],
    }
    return page("K-Drama 圣地巡礼 · 韩剧取景地地图 | AniTrip",
                "韩剧取景地：每个地点都有来源并经过核实，支持 NAVER、Kakao 导航和巡礼路线。",
                SITE + "/k-drama/", body, ld)


def render_sitemap(urls, today):
    rows = "".join(
        f"  <url><loc>{esc(u)}</loc><lastmod>{esc(m or today)}</lastmod></url>\n" for u, m in urls
    )
    return f'<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n{rows}</urlset>\n'


def robots():
    return f"User-agent: *\nAllow: /\n\nSitemap: {SITE}/sitemap.xml\n"


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def generate(data, out, today=None):
    today = today or datetime.date.today().isoformat()
    dramas, locations = organize(data)
    urls = [(SITE + "/", None), (SITE + "/k-drama/", None)]
    write(os.path.join(out, "k-drama", "index.html"), render_index(dramas))
    for slug, d in dramas.items():
        write(os.path.join(out, "k-drama", "title", slug, "index.html"), render_drama(d))
        urls.append((drama_url(slug), (d.get("updated_at") or "")[:10] or None))
    for slug, loc in locations.items():
        write(os.path.join(out, "k-drama", "location", slug, "index.html"), render_location(loc))
        urls.append((location_url(slug), None))
    write(os.path.join(out, "sitemap.xml"), render_sitemap(urls, today))
    write(os.path.join(out, "robots.txt"), robots())
    return len(dramas), len(locations)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", required=True)
    parser.add_argument("--fixture", help="本地 JSON：{scenes: [...], media: [...]}")
    args = parser.parse_args(argv)

    base, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_ANON_KEY")
    if args.fixture:
        with open(args.fixture, encoding="utf-8") as f:
            data = json.load(f)
    elif base and key:
        data = load_remote(base, key)
    else:
        print("没有 SUPABASE_URL / SUPABASE_ANON_KEY，也没有 --fixture：只生成 robots、sitemap 和首页。")
        data = {"scenes": [], "media": []}
    dramas, locations = generate(data, args.out)
    print(f"作品页 {dramas} 个，地点页 {locations} 个 → {args.out}")


if __name__ == "__main__":
    main()
