#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
韩国政府开放数据 → SQL（不直接写数据库）。

数据集：한국문화정보원_미디어콘텐츠 영상 촬영지 데이터
        https://www.data.go.kr/data/15111405/fileData.do （使用不受限制，免费）
列：연번 미디어타입 제목 장소명 장소타입 장소설명 영업시간 브레이크타임 휴무일 주소 위도 경도 전화번호 최종작성일

两种用法：

1) 暂存：把所有"드라마"行写成 SQL，插到 kr_media_locations_raw（App 读不到）。
     python3 tools/kr_gov_import.py stage --csv data.csv --out out/stage.sql
   也可以直接用开放 API（需要在 data.go.kr 申请的 serviceKey，放环境变量，不要写进命令行历史）：
     DATA_GO_KR_KEY=xxxx python3 tools/kr_gov_import.py stage --api --out out/stage.sql

2) 提升：某一部剧确定了 TMDB id 以后，把它的地点写成"待核实"的正式记录。
     python3 tools/kr_gov_import.py promote --csv data.csv --title 도깨비 --tmdb 67915 \
         --slug goblin --out out/goblin.sql
   生成的场景全是 pending，App 看不到。人工核实后，才把 drama_scenes.verification_status 改成 verified。

脚本会跳过：坐标不在韩国范围内的、没有地点名或标题的行。结果和跳过数量打印在终端。
"""
import argparse
import csv
import hashlib
import io
import json
import os
import re
import sys
import urllib.parse
import urllib.request

DATASET = "15111405"
DATASET_URL = "https://www.data.go.kr/data/15111405/fileData.do"
API_URL = (
    "https://api.odcloud.kr/api/15111405/v1/"
    "uddi:d8741b9c-f484-4ea8-8f54-bd21ab62de14"
)

# 韩国大致范围（含济州、独岛附近）
KR_LAT = (32.8, 38.9)
KR_LNG = (124.0, 132.0)

COLUMNS = {
    "id": "연번",
    "media_type": "미디어타입",
    "title": "제목",
    "place_name": "장소명",
    "place_type": "장소타입",
    "description": "장소설명",
    "opening_hours": "영업시간",
    "break_time": "브레이크타임",
    "closed_days": "휴무일",
    "address": "주소",
    "latitude": "위도",
    "longitude": "경도",
    "phone": "전화번호",
    "last_written": "최종작성일",
}

# 行政区：数据里的写法 → 统一写法
REGIONS = {
    "서울": "서울특별시", "서울특별시": "서울특별시",
    "부산": "부산광역시", "부산광역시": "부산광역시",
    "대구": "대구광역시", "대구광역시": "대구광역시",
    "인천": "인천광역시", "인천광역시": "인천광역시",
    "광주": "광주광역시", "광주광역시": "광주광역시",
    "대전": "대전광역시", "대전광역시": "대전광역시",
    "울산": "울산광역시", "울산광역시": "울산광역시",
    "세종": "세종특별자치시", "세종특별자치시": "세종특별자치시",
    "경기": "경기도", "경기도": "경기도",
    "강원": "강원특별자치도", "강원도": "강원특별자치도", "강원특별자치도": "강원특별자치도",
    "충북": "충청북도", "충청북도": "충청북도",
    "충남": "충청남도", "충청남도": "충청남도",
    "전북": "전북특별자치도", "전라북도": "전북특별자치도", "전북특별자치도": "전북특별자치도",
    "전남": "전라남도", "전라남도": "전라남도",
    "경북": "경상북도", "경상북도": "경상북도",
    "경남": "경상남도", "경상남도": "경상남도",
    "제주": "제주특별자치도", "제주도": "제주특별자치도", "제주특별자치도": "제주특별자치도",
}

CATEGORY_WORDS = [
    ("cafe", ("카페", "커피", "베이커리", "찻집")),
    ("beach", ("해변", "해수욕장", "방파제", "항구", "바다", "포구")),
    ("station", ("역", "터미널", "공항")),
    ("palace", ("궁", "고궁", "한옥", "성곽")),
    ("park", ("공원", "숲", "정원", "수목원", "산책")),
    ("street", ("거리", "길", "골목", "시장", "다리")),
]


def clean(value):
    if value is None:
        return ""
    return str(value).replace("\x00", "").strip()


def to_float(value):
    try:
        return float(clean(value))
    except ValueError:
        return None


def in_korea(lat, lng):
    return (
        lat is not None
        and lng is not None
        and KR_LAT[0] <= lat <= KR_LAT[1]
        and KR_LNG[0] <= lng <= KR_LNG[1]
    )


def parse_address(address):
    """返回 (行政区, 市/区)。认不出就是空串。"""
    parts = clean(address).split()
    if not parts:
        return "", ""
    region = REGIONS.get(parts[0], "")
    city = parts[1] if region and len(parts) > 1 else ""
    return region, city


def category_of(place_type, place_name):
    text = f"{clean(place_type)} {clean(place_name)}"
    for category, words in CATEGORY_WORDS:
        if any(word in text for word in words):
            return category
    return "other"


EPISODE_RE = re.compile(r"(\d+)\s*(?:[~∼\-–,]\s*\d+\s*)*회")
# Unknown episodes in the original import often use 화 instead of 회.
# Accept explicit episode numbers only, not e.g. 2화장실, 3화재, or a range.
SINGLE_HWA = re.compile(r"(?<!\d)([1-9]\d?)\s*화(?=에서|에|의|[. ,()~]|$)")


def single_hwa(description):
    text = clean(description)
    if re.search(r"시즌|전체\s*\d|전편\s*\d|\d\s*[~∼,–-]\s*\d|\d\s*회", text):
        return None
    numbers = set(SINGLE_HWA.findall(text))
    if numbers != set(re.findall(r"(\d+)\s*화", text)):
        return None
    return int(numbers.pop()) if len(numbers) == 1 else None


KNOWN_TYPES = {"cafe", "station", "restaurant", "stay", "store"}


def episode_of(description):
    """从"6회에서 ..."、"1~2회" 这类说明里取第一集。没有就是 None。"""
    m = EPISODE_RE.search(clean(description))
    return int(m.group(1)) if m else single_hwa(description)


def category_for(item):
    t = clean(item["place_type"]).lower()
    return t if t in KNOWN_TYPES else category_of(item["place_type"], item["place_name"])


def location_slug(name, lat, lng):
    """同名且坐标（约 1 米内）相同才算同一个地点。"""
    key = f"{clean(name)}|{lat:.5f}|{lng:.5f}"
    return "kr-" + hashlib.sha1(key.encode("utf-8")).hexdigest()[:12]


def sql(value):
    """SQL 文本字面量；None / 空串 → null。"""
    if value is None or value == "":
        return "null"
    return "'" + str(value).replace("'", "''") + "'"


def int_sql(value):
    return "null" if value is None else str(int(value))


def num(value):
    return "null" if value is None else repr(float(value))


def read_csv(path):
    with open(path, "rb") as handle:
        raw = handle.read()
    for encoding in ("utf-8-sig", "cp949"):
        try:
            text = raw.decode(encoding)
            break
        except UnicodeDecodeError:
            continue
    else:
        raise SystemExit("无法识别 CSV 编码（试过 utf-8 和 cp949）")
    return list(csv.DictReader(io.StringIO(text)))


def read_api(key, per_page=1000):
    rows, page = [], 1
    while True:
        query = urllib.parse.urlencode(
            {"page": page, "perPage": per_page, "serviceKey": key}
        )
        with urllib.request.urlopen(f"{API_URL}?{query}", timeout=60) as res:
            body = json.loads(res.read().decode("utf-8"))
        data = body.get("data") or []
        rows.extend(data)
        if len(rows) >= body.get("totalCount", 0) or not data:
            return rows
        page += 1


def normalize(rows):
    """把原始行整理成统一的字典，并统计跳过的行。"""
    out, skipped = [], {"not_drama": 0, "no_title_or_place": 0, "bad_coords": 0}
    for row in rows:
        item = {key: clean(row.get(col)) for key, col in COLUMNS.items()}
        media = item["media_type"].lower()
        if "드라마" not in media and media != "drama":
            skipped["not_drama"] += 1
            continue
        if not item["title"] or not item["place_name"]:
            skipped["no_title_or_place"] += 1
            continue
        lat, lng = to_float(item["latitude"]), to_float(item["longitude"])
        if not in_korea(lat, lng):
            skipped["bad_coords"] += 1
            continue
        item["latitude"], item["longitude"] = lat, lng
        out.append(item)
    return out, skipped


def stage_sql(items):
    lines = [
        "-- 由 tools/kr_gov_import.py stage 生成。只写暂存表，可重复执行。",
        "begin;",
    ]
    for it in items:
        lines.append(
            "insert into public.kr_media_locations_raw "
            "(dataset, source_id, media_type, title, place_name, place_type, description, "
            "opening_hours, break_time, closed_days, address, latitude, longitude, phone, last_written) values ("
            + ", ".join(
                [
                    sql(DATASET), sql(it["id"]), sql(it["media_type"]), sql(it["title"]),
                    sql(it["place_name"]), sql(it["place_type"]), sql(it["description"]),
                    sql(it["opening_hours"]), sql(it["break_time"]), sql(it["closed_days"]),
                    sql(it["address"]), num(it["latitude"]), num(it["longitude"]),
                    sql(it["phone"]), sql(it["last_written"]),
                ]
            )
            + ") on conflict (dataset, source_id) do nothing;"
        )
    lines.append("commit;")
    return "\n".join(lines) + "\n"


def promote_sql(items, title, tmdb_id, slug):
    rows = [it for it in items if it["title"] == title]
    if not rows:
        raise SystemExit(f"数据里没有标题为 {title!r} 的行")
    lines = [
        f"-- 由 tools/kr_gov_import.py promote 生成：{title}（TMDB {tmdb_id}），{len(rows)} 行。",
        "-- 全部 pending。核实前 App 看不到。可重复执行。",
        "begin;",
        "insert into public.dramas (tmdb_id, title, original_title, slug, original_language) "
        f"values ({int(tmdb_id)}, {sql(title)}, {sql(title)}, {sql(slug)}, 'ko') "
        "on conflict (tmdb_id) do nothing;",
    ]
    seen = set()
    for it in rows:
        loc = location_slug(it["place_name"], it["latitude"], it["longitude"])
        region, city = parse_address(it["address"])
        if loc not in seen:
            seen.add(loc)
            lines.append(
                "insert into public.kr_locations "
                "(slug, name, name_ko, address, address_ko, latitude, longitude, region, city, "
                "category, description, opening_hours) values ("
                + ", ".join(
                    [
                        sql(loc), sql(it["place_name"]), sql(it["place_name"]),
                        sql(it["address"]), sql(it["address"]),
                        num(it["latitude"]), num(it["longitude"]),
                        sql(region), sql(city),
                        sql(category_for(it)),
                        sql(it["description"]), sql(it["opening_hours"]),
                    ]
                )
                + ") on conflict (slug) do nothing;"
            )
            lines.append(
                "insert into public.location_sources "
                "(location_id, source_name, source_url, source_type, evidence_description, verification_status) "
                f"select id, {sql('한국문화정보원 미디어콘텐츠 영상 촬영지 데이터')}, {sql(DATASET_URL)}, 'government', "
                f"{sql('연번 ' + it['id'] + ', 최종작성일 ' + it['last_written'])}, 'pending' "
                f"from public.kr_locations where slug = {sql(loc)} "
                "and not exists (select 1 from public.location_sources s where s.location_id = kr_locations.id "
                f"and s.source_url = {sql(DATASET_URL)});"
            )
        lines.append(
            "insert into public.drama_scenes (drama_id, location_id, episode_number, scene_title, scene_description, verification_status, collected_by) "
            f"select d.id, l.id, {int_sql(episode_of(it['description']))}, {sql(it['place_name'])}, {sql(it['description'])}, 'pending', 'gov_data' "
            f"from public.dramas d, public.kr_locations l where d.tmdb_id = {int(tmdb_id)} and l.slug = {sql(loc)} "
            "and not exists (select 1 from public.drama_scenes x where x.drama_id = d.id and x.location_id = l.id);"
        )
    lines.append("commit;")
    return "\n".join(lines) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="cmd", required=True)
    batch = sub.add_parser("batch", help="一次提升多部剧：--map 是 [{title,tmdb,slug}] 的 JSON")
    batch.add_argument("--csv")
    batch.add_argument("--map", required=True)
    batch.add_argument("--out", required=True)
    for name in ("stage", "promote"):
        p = sub.add_parser(name)
        p.add_argument("--csv", help="从 data.go.kr 下载的 CSV")
        p.add_argument("--api", action="store_true", help="用开放 API（环境变量 DATA_GO_KR_KEY）")
        p.add_argument("--out", required=True)
        if name == "promote":
            p.add_argument("--title", required=True, help="数据里的剧名（韩文）")
            p.add_argument("--tmdb", required=True, type=int)
            p.add_argument("--slug", required=True)
    args = parser.parse_args(argv)

    if args.cmd == "batch":
        items, skipped = normalize(read_csv(args.csv))
        with open(args.map, encoding="utf-8") as f:
            wanted = json.load(f)
        parts = ["-- 由 tools/kr_gov_import.py batch 生成。全部 pending。\n"]
        for w in wanted:
            parts.append(promote_sql(items, w["title"], w["tmdb"], w["slug"]))
            print(f"{w['title']}: {sum(1 for i in items if i['title'] == w['title'])} 行")
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as f:
            f.write("\n".join(parts))
        print(f"已写 {args.out}")
        return

    if args.api:
        key = os.environ.get("DATA_GO_KR_KEY")
        if not key:
            raise SystemExit("缺少环境变量 DATA_GO_KR_KEY")
        rows = read_api(key)
    elif args.csv:
        rows = read_csv(args.csv)
    else:
        raise SystemExit("要么 --csv 文件，要么 --api")

    items, skipped = normalize(rows)
    text = (
        stage_sql(items)
        if args.cmd == "stage"
        else promote_sql(items, args.title, args.tmdb, args.slug)
    )
    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        f.write(text)
    print(f"读入 {len(rows)} 行，可用 {len(items)} 行，跳过 {skipped}")
    print(f"已写 {args.out}")


if __name__ == "__main__":
    main()
