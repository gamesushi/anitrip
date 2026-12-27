#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
给政府数据集里的每个剧名找 TMDB 编号（经过你的 Supabase tmdb 函数，令牌不在本机）。

规则：只收"韩文原名和剧名完全一致（忽略空格、标点）"的结果；一个都不一致的不收，
有多个一致的取第一个（TMDB 按热度排序）并记进 ambiguous，供人工看。

  python3 tools/kr_tmdb_match.py --csv data_raw/media_locations.csv --out data_raw/tmdb_match.json

需要 SUPABASE_URL、SUPABASE_ANON_KEY 环境变量，或本地的 supabase.defines.json。
"""
import argparse
import collections
import concurrent.futures
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kr_gov_import as g  # noqa: E402


def norm(text):
    return re.sub(r"[\W_]+", "", g.clean(text), flags=re.UNICODE).lower()


def credentials():
    url, key = os.environ.get("SUPABASE_URL"), os.environ.get("SUPABASE_ANON_KEY")
    if url and key:
        return url.rstrip("/"), key
    with open("supabase.defines.json", encoding="utf-8") as f:
        d = json.load(f)
    return d["ANITRIP_SUPABASE_URL"].rstrip("/"), d["ANITRIP_SUPABASE_ANON_KEY"]


def search(base, key, title, retries=3):
    url = f"{base}/functions/v1/tmdb?" + urllib.parse.urlencode(
        {"path": "/search/tv", "query": title, "language": "ko-KR"}
    )
    req = urllib.request.Request(url, headers={"apikey": key, "Authorization": "Bearer " + key})
    for attempt in range(retries):
        try:
            with urllib.request.urlopen(req, timeout=30) as res:
                return json.loads(res.read().decode("utf-8")).get("results", [])
        except Exception:
            time.sleep(1 + attempt * 2)
    return None


def match(title, results):
    """返回 (命中列表)。命中 = 韩语原名与剧名规范化后相同。"""
    want = norm(title)
    return [
        r for r in results
        if r.get("original_language") == "ko" and norm(r.get("original_name")) == want
    ]


def slug_for(title, tmdb_id, english_name=""):
    base = re.sub(r"[^a-z0-9]+", "-", (english_name or "").lower()).strip("-")
    return base or f"tmdb-{tmdb_id}"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--csv", required=True)
    parser.add_argument("--out", required=True)
    parser.add_argument("--workers", type=int, default=6)
    args = parser.parse_args(argv)

    items, _ = g.normalize(g.read_csv(args.csv))
    counts = collections.Counter(i["title"] for i in items)
    base, key = credentials()

    done = {}
    if os.path.exists(args.out):
        with open(args.out, encoding="utf-8") as f:
            done = {d["title"]: d for d in json.load(f).get("results", [])}

    todo = [t for t in counts if t not in done]
    print(f"{len(counts)} 部剧，已有 {len(done)}，待查 {len(todo)}")

    def work(title):
        results = search(base, key, title)
        if results is None:
            return {"title": title, "error": True}
        hits = match(title, results)
        if not hits:
            return {"title": title, "tmdb": None, "rows": counts[title]}
        first = hits[0]
        return {
            "title": title, "tmdb": first["id"], "rows": counts[title],
            "year": (first.get("first_air_date") or "")[:4],
            "ambiguous": len(hits) > 1,
            "others": [h["id"] for h in hits[1:]],
        }

    with concurrent.futures.ThreadPoolExecutor(max_workers=args.workers) as pool:
        for n, result in enumerate(pool.map(work, todo), 1):
            done[result["title"]] = result
            if n % 100 == 0:
                print(f"  {n}/{len(todo)}")

    results = sorted(done.values(), key=lambda d: -(d.get("rows") or 0))
    # slug：先用 tmdb-<id>，保证唯一；已有的 10 部沿用原来的英文 slug
    known = {}
    batch1 = os.path.join(os.path.dirname(os.path.abspath(__file__)), "data", "batch1_dramas.json")
    if os.path.exists(batch1):
        with open(batch1, encoding="utf-8") as f:
            known = {d["tmdb"]: d["slug"] for d in json.load(f)}
    used = set()
    for r in results:
        if r.get("tmdb"):
            slug = known.get(r["tmdb"]) or f"tmdb-{r['tmdb']}"
            if slug in used:
                r["tmdb"] = None
                r["duplicate_tmdb"] = True
                continue
            used.add(slug)
            r["slug"] = slug

    matched = [r for r in results if r.get("tmdb")]
    summary = {
        "titles": len(results),
        "matched": len(matched),
        "unmatched": sum(1 for r in results if not r.get("tmdb") and not r.get("error")),
        "errors": sum(1 for r in results if r.get("error")),
        "ambiguous": sum(1 for r in matched if r.get("ambiguous")),
        "rows_covered": sum(r["rows"] for r in matched),
        "rows_total": sum(r["rows"] for r in results),
    }
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump({"summary": summary, "results": results}, f, ensure_ascii=False, indent=1)
    print(json.dumps(summary, ensure_ascii=False))


if __name__ == "__main__":
    main()
