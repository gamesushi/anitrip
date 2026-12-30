"""Read-only comparison of KCISA's annual location POIs and AniTrip filming records.

Accept the public preview JSON or an independently obtained CSV. Never infer a
drama, episode, or image from a nearby POI. Outputs contain only match metrics
and identifiers from AniTrip and the 2022 public data, not the new POI data.
"""
import argparse
import csv
import json
import math
import re
from collections import defaultdict
from pathlib import Path

from kr_gov_import import REGIONS, clean, in_korea, location_slug, read_csv, to_float

REQUIRED = {"POI_ID", "POI_NM", "LC_LA", "LC_LO"}
RADII = (25, 50, 100, 250)


def read_annual(path):
    if path.suffix.lower() == ".csv":
        rows = read_csv(path)
    else:
        table = json.loads(path.read_text(encoding="utf-8-sig"))["data"]
        cols = [col.lstrip("\ufeff") for col in table[0]]
        rows = []
        for row in table[1:]:
            if len(row) != len(cols):
                raise ValueError("Inconsistent preview columns")
            rows.append(dict(zip(cols, [x.removeprefix('"').removesuffix('"') for x in row])))
    if not rows or not REQUIRED.issubset(rows[0]):
        raise ValueError("Missing KCISA POI columns or empty file")
    return rows


def point(name, lat, lon):
    name = clean(name)
    lat, lon = to_float(lat), to_float(lon)
    if name and in_korea(lat, lon):
        return name, lat, lon


def distance(a, b):
    lat1, lon1, lat2, lon2 = map(math.radians, (*a[1:], *b[1:]))
    h = (math.sin((lat2 - lat1) / 2) ** 2
         + math.cos(lat1) * math.cos(lat2) * math.sin((lon2 - lon1) / 2) ** 2)
    return 12742000 * math.asin(math.sqrt(h))


def district(region, city):
    # Match only known administrative renames, never infer region from coordinates.
    return REGIONS.get(region, region), city


def annual_address(row):
    keys = ("CTPRVN_NM", "SIGNGU_NM", "RDNMADR_NM", "BULD_NO")
    region, city, road, num = [clean(row.get(k)) for k in keys]
    if region and city and road and re.fullmatch(r"[0-9]+(?:-[0-9]+)?", num):
        return (*district(region, city), road, num)


def old_address(text):
    parts = clean(text).replace(",", " ").split()
    if len(parts) < 4:
        return None
    for road, num in zip(parts[2:], parts[3:]):
        if road.endswith(("로", "길")) and re.fullmatch(r"[0-9]+(?:-[0-9]+)?", num):
            return (*district(*parts[:2]), road, num)


def compare(annual, pools, addresses):
    stats = {key: {"places": len(pool), "same_name_and_coords": 0,
                   "same_address": 0, "same_address_within_250m": 0,
                   "nearby_pois": {r: 0 for r in RADII}, "places_within_100m": 0}
             for key, pool in pools.items()}
    by_address = defaultdict(set)
    for (key, slug), texts in addresses.items():
        for text in texts:
            addr = old_address(text)
            if addr:
                by_address[key, addr].add(slug)
    seen = {}
    reached = {key: set() for key in pools}
    output = []
    for n, row in enumerate(annual, 1):
        p = point(row["POI_NM"], row["LC_LA"], row["LC_LO"])
        if not p:
            continue
        identity = (clean(row["POI_ID"]), location_slug(*p))
        if identity in seen:
            continue
        seen[identity] = n
        entry = {"row": n}
        addr = annual_address(row)
        for key, pool in pools.items():
            if not pool:
                continue
            same = by_address.get((key, addr), set())
            stats[key]["same_address"] += int(bool(same))
            stats[key]["same_address_within_250m"] += int(
                any(distance(p, pool[slug]) <= 250 for slug in same))
            entry[key + "_same_address"] = " | ".join(sorted(same))
            exact = location_slug(*p) in pool
            stats[key]["same_name_and_coords"] += int(exact)
            # The window encloses the largest radius throughout Korea.
            pairs = [(distance(p, q), slug) for slug, q in pool.items()
                     if abs(q[1]-p[1]) < .003 and abs(q[2]-p[2]) < .004]
            hits = sorted((d, slug) for d, slug in pairs if d <= max(RADII))
            for radius in RADII:
                if hits and hits[0][0] <= radius:
                    stats[key]["nearby_pois"][radius] += 1
            reached[key].update(slug for d, slug in hits if d <= 100)
            entry[key + "_exact"] = exact
            entry[key + "_within_250m"] = " | ".join(f"{s} {d:.1f}m" for d, s in hits)
        output.append(entry)
    for key in pools:
        stats[key]["places_within_100m"] = len(reached[key])
    return stats, output


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--annual", required=True, type=Path)
    parser.add_argument("--old", default="data_raw/media_locations.csv")
    parser.add_argument("--scenes", required=True, type=Path)
    parser.add_argument("--out", required=True, type=Path)
    args = parser.parse_args()
    annual = read_annual(args.annual)
    old = read_csv(args.old)
    pools = {"old": {}, "drama": {}, "app": {}, "missing": {}}
    addresses = defaultdict(set)
    drama = 0
    for r in old:
        p = point(r["장소명"], r["위도"], r["경도"])
        if p:
            addresses["old", location_slug(*p)].add(r["주소"])
            pools["old"][location_slug(*p)] = p
            if r["미디어타입"].strip().lower() == "drama":
                addresses["drama", location_slug(*p)].add(r["주소"])
                drama += 1
                pools["drama"][location_slug(*p)] = p
    frames = json.loads(Path("tools/data/kr_frames.json").read_text())
    done = {f["slug"] for f in frames}
    scenes = json.loads(args.scenes.read_text())
    if isinstance(scenes, dict):
        scenes = scenes["scenes"]
    for r in scenes + json.loads(Path("assets/kr_explore.json").read_text())["reviewed"]:
        loc = r["kr_locations"]
        p = point(loc["name_ko"], loc["latitude"], loc["longitude"])
        if p:
            addresses["app", loc["slug"]].add(loc["address_ko"])
            if loc["slug"] not in done:
                addresses["missing", loc["slug"]].add(loc["address_ko"])
            pools["app"][loc["slug"]] = p
    pools["missing"] = {k: v for k, v in pools["app"].items() if k not in done}
    stats, results = compare(annual, pools, addresses)
    summary = dict(input_type="csv" if args.annual.suffix.lower() == ".csv" else "preview",
                   rows=len(annual), valid_distinct=len(results), old_rows=len(old),
                   old_drama_valid_rows=drama, comparison=stats)
    args.out.mkdir(exist_ok=True, parents=True)
    with (args.out / "candidates.csv").open("w", encoding="utf-8-sig", newline="") as out:
        writer = csv.DictWriter(out, fieldnames=list(results[0]) if results else ["row"])
        writer.writeheader()
        writer.writerows(results)
    (args.out / "summary.json").write_text(json.dumps(summary, indent=2) + "\n")
    print(json.dumps(summary))


if __name__ == "__main__":
    main()
