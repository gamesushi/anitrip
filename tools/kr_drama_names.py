#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
给已导入的韩剧补中文名和可读的网址名（slug）。名字来自 TMDB（经你的 tmdb 函数）。

  python3 tools/kr_drama_names.py --match data_raw/tmdb_match.json --out out/names.sql

规则：
  - translated_title（界面和网页上显示的名字）= TMDB 的简体中文名；没有中文译名（TMDB 会返回原名）就留空，
    这时显示韩文名。
  - slug：只改还是 tmdb-<编号> 的那些，改成英文名的短横线写法（crash-landing-on-you）。
    英文名为空或已被占用就先加年份，再不行就保持原样。已有可读 slug 的不动。
  - 生成 SQL 文件，不连数据库；可重复执行。
需要 SUPABASE_URL、SUPABASE_ANON_KEY 环境变量，或本地的 supabase.defines.json。
"""
import argparse
import concurrent.futures
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kr_gov_import as g  # noqa: E402
import kr_tmdb_match as m  # noqa: E402

# 库里已经有、slug 不能被占用的（手工建的和首批 10 部）
EXTRA_IDS = [67915]  # 鬼怪：手工导入，不在 tmdb_match.json 里


def kebab(text):
    return re.sub(r"[^a-z0-9]+", "-", (text or "").lower()).strip("-")


def fetch_names(base, key, tmdb_id):
    out = {}
    for lang in ("zh-CN", "en-US"):
        import urllib.parse
        import urllib.request
        url = f"{base}/functions/v1/tmdb?" + urllib.parse.urlencode({"path": f"/tv/{tmdb_id}", "language": lang})
        req = urllib.request.Request(url, headers={"apikey": key, "Authorization": "Bearer " + key})
        data = None
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=30) as res:
                    data = json.loads(res.read().decode("utf-8"))
                break
            except Exception:
                import time
                time.sleep(1 + attempt * 2)
        out[lang] = data or {}
    d_zh, d_en = out["zh-CN"], out["en-US"]
    original = d_zh.get("original_name") or d_en.get("original_name") or ""
    zh = d_zh.get("name") or ""
    return {
        "tmdb": tmdb_id,
        "original": original,
        # TMDB 没有中文译名时会回退成原名：这种不算中文名
        "zh": "" if (not zh or zh == original) else zh,
        "en": d_en.get("name") or "",
        "year": (d_en.get("first_air_date") or d_zh.get("first_air_date") or "")[:4],
    }


def assign_slugs(names, taken):
    """names: [{tmdb,en,year}]，taken: 已被占用的 slug 集合。返回 {tmdb: slug}（不改的不在里面）。"""
    result = {}
    for n in sorted(names, key=lambda x: x["tmdb"]):
        base = kebab(n["en"])
        if not base:
            continue
        for candidate in (base, f"{base}-{n['year']}" if n["year"] else None):
            if candidate and candidate not in taken:
                taken.add(candidate)
                result[n["tmdb"]] = candidate
                break
    return result


def build_sql(names, slugs):
    rows = []
    for n in sorted(names, key=lambda x: x["tmdb"]):
        rows.append(
            "(%d, %s, %s)" % (n["tmdb"], g.sql(n["zh"]) + "::text" if n["zh"] else "null::text",
                              g.sql(slugs.get(n["tmdb"])) + "::text" if slugs.get(n["tmdb"]) else "null::text")
        )
    return (
        "-- 由 tools/kr_drama_names.py 生成：中文名和可读的 slug。可重复执行。\n"
        "begin;\n"
        "update public.dramas d set\n"
        "  translated_title = coalesce(v.zh, d.translated_title),\n"
        "  slug = case when d.slug like 'tmdb-%' and v.slug is not null then v.slug else d.slug end\n"
        "from (values\n" + ",\n".join(rows) + "\n) as v(tmdb, zh, slug)\n"
        "where d.tmdb_id = v.tmdb;\n"
        "commit;\n"
    )


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--match", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--workers", type=int, default=6)
    args = parser.parse_args(argv)

    with open(args.match, encoding="utf-8") as f:
        results = json.load(f)["results"]
    wanted = {r["tmdb"]: r for r in results if r.get("tmdb") and not r.get("ambiguous")}
    for extra in EXTRA_IDS:
        wanted.setdefault(extra, {"tmdb": extra, "slug": "goblin"})
    base, key = m.credentials()

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        names = list(pool.map(lambda tid: fetch_names(base, key, tid), sorted(wanted)))

    # 已经有可读 slug 的（首批 10 部、鬼怪）占着名字，不再动
    taken = {r["slug"] for r in wanted.values() if r.get("slug") and not r["slug"].startswith("tmdb-")}
    need = [n for n in names if wanted[n["tmdb"]].get("slug", "tmdb-").startswith("tmdb-")]
    slugs = assign_slugs(need, taken)

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        f.write(build_sql(names, slugs))
    print(json.dumps({
        "dramas": len(names),
        "with_chinese_name": sum(1 for n in names if n["zh"]),
        "new_slugs": len(slugs),
        "kept_tmdb_slug": len(need) - len(slugs),
    }, ensure_ascii=False))
    print(f"已写 {args.out}")


if __name__ == "__main__":
    main()
