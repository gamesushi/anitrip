"""Official filming guides. A link alone never qualifies an image for the camera."""
from collections import Counter
import json
import re
from pathlib import Path
from urllib.parse import urlsplit

from kr_gov_import import single_hwa

GUIDES = Path(__file__).with_name("data") / "kr_location_guides.json"
PUBLISHERS = {
    "mediahub.seoul.go.kr": ("首尔市政府", "Seoul Metropolitan Government"),
    "korean.visitkorea.or.kr": ("韩国观光公社", "VisitKorea"),
    "english.visitkorea.or.kr": ("韩国观光公社", "VisitKorea"),
    "tour.jeonju.go.kr": ("全州市旅游网", "Visit Jeonju"),
    "www.mof.go.kr": ("韩国海洋水产部", "Ministry of Oceans and Fisheries"),
    "www.incheon.go.kr": ("仁川广域市", "Incheon Metropolitan City"),
    "itour.incheon.go.kr": ("仁川旅游网", "Incheon Tour"),
}


def scene_key(row):
    return row["dramas"]["tmdb_id"], row["episode_number"], row["kr_locations"]["slug"]


def guide_key(g):
    return g["tmdb"], g["episode"], g["slug"]


def recover_episodes(rows, pinned):
    """Preserve explicit episodes and existing undated bindings. Never infer a frame."""
    counts = Counter((tid, slug) for tid, _, slug in map(scene_key, rows))
    fixed = []
    for row in rows:
        tid, ep, slug = scene_key(row)
        if ep is None and counts[tid, slug] == 1 and (tid, None, slug) not in pinned:
            episode = single_hwa(row.get("scene_description"))
            if episode:
                row = dict(row, episode_number=episode, recovered_episode=True)
        fixed.append(row)
    return fixed


def apply_episode_index(rows, index):
    for row in rows:
        tid = str((row.get("dramas") or {}).get("tmdb_id"))
        slug = (row.get("kr_locations") or {}).get("slug")
        episode = index.get(tid, {}).get("knownEpisodes", {}).get(slug)
        if episode and row.get("episode_number") is None:
            row = dict(row, episode_number=episode)
        yield row


def add_scenes(rows, guides):
    """Supply new scenes for existing works only. Live rows take precedence."""
    works, locations, existing = {}, {}, set()
    for row in rows:
        d, loc = row.get("dramas"), row.get("kr_locations")
        if not d or not loc:
            continue
        works[d.get("tmdb_id")] = d
        locations[loc.get("slug")] = loc
        existing.add((d.get("tmdb_id"), row.get("episode_number"), loc.get("slug")))
    result = list(rows)
    for g in guides:
        tid, ep, slug = key = guide_key(g)
        if not g.get("extra") or tid not in works or key in existing:
            continue
        if "base_episode" in g:
            base = (tid, g["base_episode"], slug)
            if base not in existing:
                raise ValueError(f"Missing original scene for {key}")
            row = next(r for r in rows if scene_key(r) == base)
            # A reviewed still may be from the first episode in "2~3화".
            # Do not infer other episodes or expand the range automatically.
            if not re.search(rf"(?<!\d){ep}\s*(?:[~～]\s*\d+\s*)?[회화]", row.get("scene_description") or ""):
                raise ValueError(f"Episode not present in original scene for {key}")
        loc = locations.get(slug)
        if not loc:
            if not g.get("location") or urlsplit(g.get("coordinate_source", "")).scheme != "https":
                raise ValueError(f"Missing location or coordinate source: {slug}")
            loc = dict(g["location"], slug=slug, id="local-" + slug)
            if not (33 <= loc["latitude"] <= 39 and 124 <= loc["longitude"] <= 132):
                raise ValueError(f"Invalid Korean coordinates: {slug}")
            locations[slug] = loc
        result.append(dict(drama_supplement=True, dramas=works[tid], kr_locations=loc,
                           episode_number=ep))
        existing.add(key)
    return result


def attach_guides(index, scenes, guides):
    keys = Counter(map(scene_key, scenes))
    for row in scenes:
        tid, ep, slug = scene_key(row)
        if row.get("recovered_episode"):
            index[str(tid)].setdefault("knownEpisodes", {})[slug] = ep
        if row.get("drama_supplement"):
            index[str(tid)].setdefault("extraScenes", []).append({
                "episode_number": ep,
                "dramas": {k: row["dramas"].get(k) for k in ("tmdb_id", "title", "translated_title")},
                "kr_locations": {k: v for k, v in row["kr_locations"].items()
                                 if k not in ("description", "address")},
            })
    for g in guides:
        tid, ep, slug = key = guide_key(g)
        url = urlsplit(g["url"])
        if url.scheme != "https" or url.netloc not in PUBLISHERS or not url.path:
            raise ValueError(f"Unrecognized official source: {url.netloc}")
        entry = index[str(tid)]
        target = entry.setdefault("guides", {})
        label = f"{ep if ep is not None else '-'}:{slug}"
        if keys[key] != 1 or label in target:
            raise ValueError(f"Missing, duplicate or ambiguous guide: {key}")
        if label not in entry.get("frames", {}) and not (g.get("zh") and g.get("en")):
            raise ValueError(f"Missing scene description: {key}")
        target[label] = dict(url=g["url"], publisher=PUBLISHERS[url.netloc],
                             zh=g.get("zh", ""), en=g.get("en", ""))
        if url.netloc == "english.visitkorea.or.kr" and "vcontsId=1660160" in url.query:
            target[label]["urlZh"] = "https://chinese.visitkorea.or.kr/svc/contents/contentsView.do?menuSn=219&vcontsId=1660156"


def scene_supplements(frames=None):
    if frames is None:
        frames = json.loads(GUIDES.with_name("kr_frames.json").read_text(encoding="utf-8"))
    return [f for f in frames if f.get("extra")]


def read_guides():
    return json.loads(GUIDES.read_text(encoding="utf-8"))
