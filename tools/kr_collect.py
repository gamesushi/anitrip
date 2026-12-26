#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
韩剧取景地：AI 采集流水线的"确定性部分"。

分工：
  - 搜索和读网页、提取候选地点：由 LLM（带搜索能力）完成，提示词见 tools/kr_collect_prompt.md。
    LLM 输出一个 candidates.json。
  - 本脚本接手：检查格式 → 来源可靠性评分 → 地理编码核对 → 去重 → 生成"待核实"SQL 和审核报告。
  脚本不连数据库，不会把任何东西标成 verified。

用法：
  # 1. 生成搜索关键词（韩/英/中），给 LLM 用
  python3 tools/kr_collect.py keywords --ko 도깨비 --en Goblin --zh 鬼怪

  # 2. 处理 LLM 给出的 candidates.json
  python3 tools/kr_collect.py build --candidates candidates.json \
      [--existing existing_locations.json] --out-dir out/goblin

  --existing：Supabase 里已有地点的导出（JSON 数组，字段见 EXISTING_FIELDS）。
  地理编码（可选）：设置环境变量 NCP_KEY_ID 和 NCP_KEY（NAVER 云平台 Geocoding），
  用来核对 LLM 给出的坐标；没设就跳过核对，报告里会写明。

candidates.json 格式见 tools/kr_collect_prompt.md。
"""
import argparse
import json
import math
import os
import re
import sys
import urllib.parse
import urllib.request
from urllib.parse import urlparse

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kr_gov_import as g  # noqa: E402

EXISTING_FIELDS = "slug, name_ko, address_ko, latitude, longitude, external_ids({provider: id})"

# ---- 1. 关键词 --------------------------------------------------------------

KO_TEMPLATES = [
    "{t} 촬영지", "{t} 촬영 장소", "{t} 성지순례", "{t} 촬영지 지도",
    "{t} 촬영지 주소", "{t} 명장면 촬영지", "드라마 {t} 촬영지 방문",
]
EN_TEMPLATES = [
    "{t} filming locations", "{t} filming locations Korea address",
    "{t} drama location guide", "where was {t} filmed",
]
ZH_TEMPLATES = ["{t} 取景地", "{t} 拍摄地 地址", "{t} 圣地巡礼 韩国", "{t} 取景地 攻略"]


def keywords(ko="", en="", zh=""):
    out = []
    for text, templates in ((ko, KO_TEMPLATES), (en, EN_TEMPLATES), (zh, ZH_TEMPLATES)):
        if text.strip():
            out.extend(t.format(t=text.strip()) for t in templates)
    return out


# ---- 2. 来源可靠性 ----------------------------------------------------------

# (域名后缀或片段, 类型, 基础分)。越靠前越优先。
SOURCE_RULES = [
    (".go.kr", "government", 0.95),
    ("visitkorea.or.kr", "tourism_agency", 0.95),
    ("knto.or.kr", "tourism_agency", 0.9),
    ("tour.go.kr", "government", 0.9),
    ("kbs.co.kr", "official_media", 0.8),
    ("tvn.cjenm.com", "official_media", 0.8),
    ("sbs.co.kr", "official_media", 0.8),
    ("mbc.co.kr", "official_media", 0.8),
    ("jtbc.co.kr", "official_media", 0.8),
    ("netflix.com", "official_media", 0.75),
    ("news.naver.com", "news", 0.6),
    ("n.news.naver.com", "news", 0.6),
    ("chosun.com", "news", 0.6),
    ("joongang.co.kr", "news", 0.6),
    ("hani.co.kr", "news", 0.6),
    ("blog.naver.com", "blog", 0.3),
    ("tistory.com", "blog", 0.3),
    ("brunch.co.kr", "blog", 0.3),
    ("instagram.com", "blog", 0.2),
]


def score_source(url):
    """返回 (source_type, 分数)。认不出的域名当 other，0.2。"""
    host = (urlparse(url).hostname or "").lower()
    for part, kind, score in SOURCE_RULES:
        if host == part.lstrip(".") or host.endswith(part) or part in host:
            return kind, score
    return "other", 0.2


def confidence(source_scores, geocode_match):
    """综合置信度：最高来源分，每多一个独立来源加一点，坐标对不上就减。
    geocode_match：True 对得上 / False 对不上 / None 没核对。"""
    if not source_scores:
        return 0.0
    ordered = sorted(source_scores, reverse=True)
    value = ordered[0] + 0.05 * min(len(ordered) - 1, 3)
    if geocode_match is False:
        value -= 0.3
    elif geocode_match is True:
        value += 0.05
    return round(max(0.0, min(0.99, value)), 2)


# ---- 3. 地理 -----------------------------------------------------------------


def haversine_m(lat1, lng1, lat2, lng2):
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lng2 - lng1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(math.sqrt(a))


def geocode_naver(address, key_id, key):
    """NAVER 地理编码。返回 (lat, lng) 或 None。网络出错抛异常由调用方处理。"""
    url = "https://maps.apigw.ntruss.com/map-geocode/v2/geocode?" + urllib.parse.urlencode(
        {"query": address}
    )
    req = urllib.request.Request(
        url,
        headers={"X-NCP-APIGW-API-KEY-ID": key_id, "X-NCP-APIGW-API-KEY": key},
    )
    with urllib.request.urlopen(req, timeout=20) as res:
        body = json.loads(res.read().decode("utf-8"))
    addrs = body.get("addresses") or []
    if not addrs:
        return None
    return float(addrs[0]["y"]), float(addrs[0]["x"])


def default_geocoder():
    key_id, key = os.environ.get("NCP_KEY_ID"), os.environ.get("NCP_KEY")
    if not key_id or not key:
        return None
    return lambda address: geocode_naver(address, key_id, key)


# ---- 4. 去重 -----------------------------------------------------------------


def norm_addr(text):
    return re.sub(r"[\s,()\-·]", "", g.clean(text))


def norm_name(text):
    return re.sub(r"[\s·\-()]", "", g.clean(text)).lower()


def names_similar(a, b):
    a, b = norm_name(a), norm_name(b)
    return bool(a) and bool(b) and (a == b or a in b or b in a)


def classify_duplicate(cand, existing):
    """和一个已有地点比较。返回 'same'（同一个地方，复用它）、'maybe'（疑似，交给人）、None。
    只靠名字永远不会得到 'same'。"""
    ext = cand.get("external_ids") or {}
    for provider, ident in ext.items():
        if ident and (existing.get("external_ids") or {}).get(provider) == ident:
            return "same"
    dist = haversine_m(cand["lat"], cand["lng"], existing["latitude"], existing["longitude"])
    name_ok = names_similar(cand["place_name"], existing.get("name_ko", ""))
    addr_ok = bool(cand.get("address")) and norm_addr(cand["address"]) == norm_addr(
        existing.get("address_ko", "")
    )
    if addr_ok and dist <= 100:
        return "same"
    if name_ok and dist <= 15:
        return "same"
    if (name_ok and dist <= 300) or (dist <= 15) or (addr_ok):
        return "maybe"
    return None


# ---- 5. 主流程 ---------------------------------------------------------------


def process(data, existing=None, geocoder=None):
    """返回 (accepted, rejected, summary)。accepted 里每项都带 slug、置信度、来源、重复判断。"""
    existing = existing or []
    drama = data.get("drama") or {}
    for field in ("title", "tmdb_id", "slug"):
        if not drama.get(field):
            raise SystemExit(f"candidates.json 的 drama 缺少 {field}")

    accepted, rejected = [], []
    by_slug = {}
    for index, raw in enumerate(data.get("candidates") or []):
        label = g.clean(raw.get("place_name")) or f"#{index}"

        def reject(reason):
            rejected.append({"place_name": label, "reason": reason})

        name = g.clean(raw.get("place_name"))
        if not name:
            reject("没有地点名")
            continue
        sources = [s for s in (raw.get("sources") or []) if g.clean(s.get("url")).startswith("http")]
        if not sources:
            reject("没有来源链接（没有来源依据的候选不收）")
            continue
        lat, lng = raw.get("lat"), raw.get("lng")
        geocode_note = "未核对"
        geocode_match = None
        address = g.clean(raw.get("address"))
        if (lat is None or lng is None) and address and geocoder:
            try:
                found = geocoder(address)
            except Exception as error:  # 网络、额度等
                found = None
                geocode_note = f"地理编码失败：{error}"
            if found:
                lat, lng = found
                geocode_note = "坐标来自 NAVER 地理编码"
        elif lat is not None and lng is not None and address and geocoder:
            try:
                found = geocoder(address)
            except Exception as error:
                found = None
                geocode_note = f"地理编码失败：{error}"
            if found:
                off = haversine_m(lat, lng, found[0], found[1])
                geocode_match = off <= 300
                geocode_note = f"与 NAVER 地理编码相差 {off:.0f} 米"
        if lat is None or lng is None:
            reject("没有坐标，也没能从地址查到")
            continue
        lat, lng = float(lat), float(lng)
        if not g.in_korea(lat, lng):
            reject("坐标不在韩国范围内")
            continue

        scored = []
        for s in sources:
            kind, score = score_source(s["url"])
            scored.append({**s, "source_type": s.get("type") or kind, "score": score})
        conf = confidence([s["score"] for s in scored], geocode_match)

        cand = {
            "place_name": name,
            "address": address,
            "lat": lat,
            "lng": lng,
            "external_ids": raw.get("external_ids") or {},
        }
        slug = g.location_slug(name, lat, lng)
        duplicate = None
        for ex in existing:
            kind = classify_duplicate(cand, ex)
            if kind == "same":
                duplicate = {"kind": "same", "slug": ex["slug"]}
                slug = ex["slug"]
                break
            if kind == "maybe" and duplicate is None:
                duplicate = {"kind": "maybe", "slug": ex["slug"]}

        # 同一批里同一个地点出现两次：合并来源，场景各自保留
        if slug in by_slug and duplicate is None:
            by_slug[slug]["extra_scenes"].append(raw)
            by_slug[slug]["sources"].extend(scored)
            by_slug[slug]["confidence"] = confidence(
                [s["score"] for s in by_slug[slug]["sources"]], geocode_match
            )
            continue

        item = {
            "slug": slug,
            "place_name": name,
            "address": address,
            "lat": lat,
            "lng": lng,
            "region": g.parse_address(address)[0],
            "city": g.parse_address(address)[1],
            "category": raw.get("category") or g.category_of(raw.get("place_type", ""), name),
            "episode": raw.get("episode"),
            "scene_description": g.clean(raw.get("scene_description")),
            "sources": scored,
            "confidence": conf,
            "geocode_note": geocode_note,
            "duplicate": duplicate,
            "extra_scenes": [],
            "external_ids": cand["external_ids"],
        }
        by_slug[slug] = item
        accepted.append(item)

    summary = {
        "total": len(data.get("candidates") or []),
        "accepted": len(accepted),
        "rejected": len(rejected),
        "same_as_existing": sum(1 for a in accepted if a["duplicate"] and a["duplicate"]["kind"] == "same"),
        "maybe_duplicate": sum(1 for a in accepted if a["duplicate"] and a["duplicate"]["kind"] == "maybe"),
        "low_confidence_under_0.5": sum(1 for a in accepted if a["confidence"] < 0.5),
    }
    return accepted, rejected, summary


def to_sql(drama, accepted):
    tmdb, slug = int(drama["tmdb_id"]), drama["slug"]
    title = drama["title"]
    lines = [
        f"-- 由 tools/kr_collect.py build 生成：{title}（TMDB {tmdb}），{len(accepted)} 个候选。",
        "-- 全部 pending，AI 采集，必须人工核实后才公开。可重复执行。",
        "begin;",
        "insert into public.dramas (tmdb_id, title, original_title, slug, original_language) "
        f"values ({tmdb}, {g.sql(title)}, {g.sql(title)}, {g.sql(slug)}, 'ko') "
        "on conflict (tmdb_id) do nothing;",
    ]
    for it in accepted:
        dup = it["duplicate"]
        reuse_existing = bool(dup and dup["kind"] == "same")
        if not reuse_existing:
            lines.append(
                "insert into public.kr_locations "
                "(slug, name, name_ko, address, address_ko, latitude, longitude, region, city, category) values ("
                + ", ".join(
                    [
                        g.sql(it["slug"]), g.sql(it["place_name"]), g.sql(it["place_name"]),
                        g.sql(it["address"]), g.sql(it["address"]),
                        g.num(it["lat"]), g.num(it["lng"]),
                        g.sql(it["region"]), g.sql(it["city"]), g.sql(it["category"]),
                    ]
                )
                + ") on conflict (slug) do nothing;"
            )
        for provider, ident in (it["external_ids"] or {}).items():
            if provider in ("visitkorea", "naver", "kakao", "osm") and ident:
                lines.append(
                    "insert into public.location_external_ids (location_id, provider, external_id) "
                    f"select id, {g.sql(provider)}, {g.sql(str(ident))} from public.kr_locations "
                    f"where slug = {g.sql(it['slug'])} on conflict (provider, external_id) do nothing;"
                )
        for s in it["sources"]:
            evidence = f"AI 采集；置信度 {it['confidence']}；{it['geocode_note']}"
            if dup and dup["kind"] == "maybe":
                evidence += f"；疑似与已有地点 {dup['slug']} 重复，需人工判断"
            if s.get("evidence"):
                evidence += f"；{g.clean(s['evidence'])[:300]}"
            lines.append(
                "insert into public.location_sources "
                "(location_id, source_name, source_url, source_type, evidence_description, verification_status) "
                f"select id, {g.sql(s.get('name') or urlparse(s['url']).hostname)}, {g.sql(s['url'])}, "
                f"{g.sql(s['source_type'] if s['source_type'] in ('government','tourism_agency','official_media','news','blog','other') else 'other')}, "
                f"{g.sql(evidence)}, 'pending' from public.kr_locations where slug = {g.sql(it['slug'])} "
                "and not exists (select 1 from public.location_sources x where x.location_id = kr_locations.id "
                f"and x.source_url = {g.sql(s['url'])});"
            )
        scenes = [it] + [
            {"episode": e.get("episode"), "scene_description": g.clean(e.get("scene_description"))}
            for e in it["extra_scenes"]
        ]
        for sc in scenes:
            ep = sc.get("episode")
            ep_sql = str(int(ep)) if isinstance(ep, int) or (isinstance(ep, str) and ep.isdigit()) else "null"
            lines.append(
                "insert into public.drama_scenes "
                "(drama_id, location_id, episode_number, scene_title, scene_description, verification_status, ai_confidence, collected_by) "
                f"select d.id, l.id, {ep_sql}, {g.sql(it['place_name'])}, {g.sql(sc.get('scene_description'))}, "
                f"'pending', {it['confidence']}, 'ai' from public.dramas d, public.kr_locations l "
                f"where d.tmdb_id = {tmdb} and l.slug = {g.sql(it['slug'])} "
                "and not exists (select 1 from public.drama_scenes x where x.drama_id = d.id "
                f"and x.location_id = l.id and x.episode_number is not distinct from {ep_sql});"
            )
    lines.append("commit;")
    return "\n".join(lines) + "\n"


def review_markdown(drama, accepted, rejected, summary):
    out = [f"# 采集审核：{drama['title']}（TMDB {drama['tmdb_id']}）", "", f"汇总：{json.dumps(summary, ensure_ascii=False)}", ""]
    out.append("## 待核实（按置信度从低到高，先看最不确定的）")
    for it in sorted(accepted, key=lambda x: x["confidence"]):
        dup = it["duplicate"]
        flag = ""
        if dup:
            flag = f" ⚠ {'复用已有地点' if dup['kind'] == 'same' else '疑似重复'} {dup['slug']}"
        out.append(f"- **{it['place_name']}** 置信度 {it['confidence']}{flag}")
        out.append(f"  - 地址：{it['address'] or '（无）'}；坐标：{it['lat']:.5f}, {it['lng']:.5f}；{it['geocode_note']}")
        if it["episode"]:
            out.append(f"  - 集数：{it['episode']}")
        for s in it["sources"]:
            out.append(f"  - 来源（{s['source_type']}，{s['score']}）：{s['url']}")
    if rejected:
        out += ["", "## 被拒绝"]
        out += [f"- {r['place_name']}：{r['reason']}" for r in rejected]
    return "\n".join(out) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    k = sub.add_parser("keywords")
    k.add_argument("--ko", default="")
    k.add_argument("--en", default="")
    k.add_argument("--zh", default="")
    b = sub.add_parser("build")
    b.add_argument("--candidates", required=True)
    b.add_argument("--existing")
    b.add_argument("--out-dir", required=True)
    args = parser.parse_args(argv)

    if args.cmd == "keywords":
        for line in keywords(args.ko, args.en, args.zh):
            print(line)
        return

    with open(args.candidates, encoding="utf-8") as f:
        data = json.load(f)
    existing = []
    if args.existing:
        with open(args.existing, encoding="utf-8") as f:
            existing = json.load(f)
    geocoder = default_geocoder()
    accepted, rejected, summary = process(data, existing, geocoder)
    os.makedirs(args.out_dir, exist_ok=True)
    with open(os.path.join(args.out_dir, "import.sql"), "w", encoding="utf-8") as f:
        f.write(to_sql(data["drama"], accepted))
    with open(os.path.join(args.out_dir, "review.md"), "w", encoding="utf-8") as f:
        f.write(review_markdown(data["drama"], accepted, rejected, summary))
    print(json.dumps(summary, ensure_ascii=False))
    print("地理编码：" + ("已启用" if geocoder else "未启用（没设 NCP_KEY_ID / NCP_KEY）"))
    print(f"已写 {args.out_dir}/import.sql 和 review.md")


if __name__ == "__main__":
    main()
