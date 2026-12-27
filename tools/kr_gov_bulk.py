#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
政府数据集 → 全量导入 SQL（紧凑的多行 INSERT，用 psql 一次执行）。

输入：CSV 和 kr_tmdb_match.py 生成的 tmdb_match.json。
只导入"能确定 TMDB 编号"的剧：没匹配上的、有多个同名的（可能认错）都跳过，并写进报告。
全部是 pending；核实用 verify 文件（先做坐标合理性检查，不通过的标"需要更新"，认不出地区的留 pending）。

  python3 tools/kr_gov_bulk.py --csv data_raw/media_locations.csv \
      --match data_raw/tmdb_match.json --out-dir out/all

  psql "<连接串>" -v ON_ERROR_STOP=1 -f out/all/01_dramas.sql   # 依次执行 01..NN，再执行 verify
所有语句都可重复执行（on conflict do nothing / not exists）。
"""
import argparse
import collections
import glob
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kr_gov_import as g  # noqa: E402

# 各行政区的大致范围（南, 西, 北, 东），故意放宽，只用来抓明显错误（比如经度落在黄海里）
BOX = {
    "서울특별시": (37.40, 126.73, 37.72, 127.19), "인천광역시": (37.20, 125.9, 37.80, 126.80),
    "경기도": (36.85, 126.35, 38.35, 127.90), "강원특별자치도": (37.0, 127.0, 38.65, 129.4),
    "부산광역시": (34.9, 128.75, 35.4, 129.3), "제주특별자치도": (33.0, 126.1, 33.6, 127.0),
    "충청남도": (35.95, 125.9, 37.15, 127.7), "충청북도": (36.0, 127.2, 37.3, 128.7),
    "전북특별자치도": (35.2, 126.3, 36.2, 127.9), "전라남도": (34.1, 125.0, 35.5, 127.8),
    "경상북도": (35.55, 128.0, 37.6, 130.95), "경상남도": (34.5, 127.6, 35.9, 129.4),
    "대구광역시": (35.6, 128.3, 36.05, 128.85), "대전광역시": (36.15, 127.2, 36.55, 127.6),
    "광주광역시": (35.0, 126.6, 35.3, 127.0), "울산광역시": (35.35, 128.9, 35.75, 129.5),
    "세종특별자치시": (36.4, 127.1, 36.75, 127.4),
}
CHUNK_BYTES = 600_000
ROWS_PER_INSERT = 300


def region_check(item):
    """返回 'ok' / 'bad'（坐标不在地址所写区域内）/ 'unknown'（认不出行政区）。"""
    region, _ = g.parse_address(item["address"])
    if not region:
        return "unknown"
    s, w, n, e = BOX[region]
    return "ok" if s <= item["latitude"] <= n and w <= item["longitude"] <= e else "bad"


def values(rows):
    return ",\n".join("(" + ", ".join(r) + ")" for r in rows)


def chunks(rows, size=ROWS_PER_INSERT):
    for i in range(0, len(rows), size):
        yield rows[i:i + size]


def build(items, matches):
    """返回 (sections, report)。sections 是按顺序的 SQL 语句列表。"""
    usable = {}
    skipped = collections.Counter()
    for m in matches:
        if m.get("tmdb") and not m.get("ambiguous"):
            usable[m["title"]] = m
        elif m.get("ambiguous"):
            skipped["有多个同名，跳过"] += m["rows"]
        else:
            skipped["没匹配到 TMDB，跳过"] += m.get("rows", 0)

    dramas = [
        [str(int(m["tmdb"])), g.sql(t), g.sql(t), g.sql(m["slug"]), "'ko'"]
        for t, m in sorted(usable.items(), key=lambda kv: kv[1]["tmdb"])
    ]

    locs, sources, scenes, seen_scene = {}, {}, [], set()
    checks = collections.Counter()
    bad, unknown = {}, {}
    for it in items:
        m = usable.get(it["title"])
        if not m:
            continue
        slug = g.location_slug(it["place_name"], it["latitude"], it["longitude"])
        region, city = g.parse_address(it["address"])
        if slug not in locs:
            locs[slug] = [
                g.sql(slug), g.sql(it["place_name"]), g.sql(it["place_name"]),
                g.sql(it["address"]), g.sql(it["address"]),
                g.num(it["latitude"]), g.num(it["longitude"]),
                g.sql(region), g.sql(city), g.sql(g.category_for(it)),
                g.sql(it["opening_hours"]),
            ]
            sources[slug] = [g.sql(slug), g.sql(f"연번 {it['id']}, 최종작성일 {it['last_written']}")]
            state = region_check(it)
            checks[state] += 1
            if state == "bad":
                bad[slug] = (it["title"], it["place_name"], it["latitude"], it["longitude"])
            elif state == "unknown":
                unknown[slug] = (it["title"], it["place_name"], it["address"])
        key = (m["tmdb"], slug)
        if key in seen_scene:
            continue
        seen_scene.add(key)
        scenes.append([
            str(int(m["tmdb"])), g.sql(slug), g.int_sql(g.episode_of(it["description"])),
            g.sql(it["place_name"]), g.sql(it["description"]),
        ])

    sections = []
    sections.append(
        "insert into public.dramas (tmdb_id, title, original_title, slug, original_language) values\n"
        + values(dramas) + "\non conflict (tmdb_id) do nothing;"
    )
    for part in chunks(list(locs.values())):
        sections.append(
            "insert into public.kr_locations (slug, name, name_ko, address, address_ko, latitude, longitude, "
            "region, city, category, opening_hours) values\n" + values(part) + "\non conflict (slug) do nothing;"
        )
    for part in chunks(list(sources.values())):
        sections.append(
            "insert into public.location_sources (location_id, source_name, source_url, source_type, "
            "evidence_description, verification_status)\n"
            f"select l.id, {g.sql('한국문화정보원 미디어콘텐츠 영상 촬영지 데이터')}, {g.sql(g.DATASET_URL)}, 'government', v.ev, 'pending'\n"
            "from (values\n" + values(part) + "\n) as v(slug, ev) join public.kr_locations l on l.slug = v.slug\n"
            f"where not exists (select 1 from public.location_sources x where x.location_id = l.id and x.source_url = {g.sql(g.DATASET_URL)});"
        )
    for part in chunks(scenes):
        sections.append(
            "insert into public.drama_scenes (drama_id, location_id, episode_number, scene_title, scene_description, "
            "verification_status, collected_by)\n"
            "select d.id, l.id, v.ep::int, v.title, v.descr, 'pending', 'gov_data'\n"
            "from (values\n" + values(part) + "\n) as v(tmdb, slug, ep, title, descr)\n"
            "join public.dramas d on d.tmdb_id = v.tmdb join public.kr_locations l on l.slug = v.slug\n"
            "where not exists (select 1 from public.drama_scenes x where x.drama_id = d.id and x.location_id = l.id);"
        )

    quoted = lambda d: ", ".join(g.sql(s) for s in d) or "''"
    verify = f"""-- 政府数据（collected_by = 'gov_data'）批量核实。
-- 已做的检查：坐标落在地址所写的行政区范围内。没做的检查：地点是否真是该剧的拍摄地。
-- 坐标明显错误的 {len(bad)} 处标为"需要更新"；认不出行政区的 {len(unknown)} 处保持"待核实"。
begin;

update public.drama_scenes set verification_status = 'needs_update'
where collected_by = 'gov_data' and verification_status = 'pending'
  and location_id in (select id from public.kr_locations where slug in ({quoted(bad)}));

update public.location_sources set verification_status = 'verified', verified_at = now()
where source_type = 'government' and verification_status = 'pending'
  and location_id in (
    select s.location_id from public.drama_scenes s
    where s.collected_by = 'gov_data' and s.verification_status = 'pending'
      and s.location_id not in (select id from public.kr_locations where slug in ({quoted(list(unknown))}))
  );

update public.drama_scenes set verification_status = 'verified'
where collected_by = 'gov_data' and verification_status = 'pending'
  and location_id not in (select id from public.kr_locations where slug in ({quoted(list(unknown))}));

commit;
"""
    report = {
        "dramas": len(dramas), "locations": len(locs), "scenes": len(scenes),
        "skipped_rows_by_reason": dict(skipped),
        "coordinate_check": dict(checks),
        "bad_coordinates": [{"slug": s, "title": v[0], "place": v[1], "lat": v[2], "lng": v[3]} for s, v in bad.items()],
        "unknown_region_count": len(unknown),
    }
    return sections, verify, report


def write_chunks(sections, out_dir):
    for old in glob.glob(os.path.join(out_dir, "[0-9][0-9]_*.sql")):
        os.remove(old)
    files, buf, size, n = [], [], 0, 1

    def flush():
        nonlocal buf, size, n
        if buf:
            path = os.path.join(out_dir, f"{n:02d}_import.sql")
            with open(path, "w", encoding="utf-8") as f:
                f.write("begin;\n" + "\n\n".join(buf) + "\ncommit;\n")
            files.append(path)
            n += 1
            buf, size = [], 0

    for s in sections:
        if size + len(s.encode("utf-8")) > CHUNK_BYTES:
            flush()
        buf.append(s)
        size += len(s.encode("utf-8"))
    flush()
    return files


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--csv", required=True)
    parser.add_argument("--match", required=True)
    parser.add_argument("--out-dir", required=True)
    args = parser.parse_args(argv)

    items, _ = g.normalize(g.read_csv(args.csv))
    with open(args.match, encoding="utf-8") as f:
        matches = json.load(f)["results"]
    sections, verify, report = build(items, matches)
    os.makedirs(args.out_dir, exist_ok=True)
    files = write_chunks(sections, args.out_dir)
    with open(os.path.join(args.out_dir, "99_verify.sql"), "w", encoding="utf-8") as f:
        f.write(verify)
    with open(os.path.join(args.out_dir, "report.json"), "w", encoding="utf-8") as f:
        json.dump(report, f, ensure_ascii=False, indent=1)
    print(json.dumps({k: v for k, v in report.items() if k != "bad_coordinates"}, ensure_ascii=False))
    print(f"{len(files)} 个导入文件 + 99_verify.sql → {args.out_dir}")


if __name__ == "__main__":
    main()
