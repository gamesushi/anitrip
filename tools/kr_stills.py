#!/usr/bin/env python3
"""Refresh the shared TMDB path index. Run python3 tools/kr_stills.py at the repo root."""
import argparse
import csv
import hashlib
import json
import re
import time
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from gen_kdrama_seo import STILL_INDEX, load_remote
from kr_tmdb_match import credentials
from kr_location_guides import add_scenes, attach_guides, read_guides, scene_key, guide_key, recover_episodes, scene_supplements

# Can't Lose has duplicate records (same Korean title, 2011-08-24, 18 episodes).
# Locations reference 208164. The complete cast and images are on 42015.
ARTWORK_IDS = {208164: 42015}


# Verified by original title and premiere date. TVmaze API (CC BY-SA).
# https://www.tvmaze.com/shows/48923/springtime
# https://www.tvmaze.com/shows/23891/la-dolce-vita
# https://www.tvmaze.com/shows/19985/basketball
TVMAZE_BACKGROUNDS = {53604: "263/657569", 31444: "222/555953", 50552: "222/555870"}


# Official episode/clip previews, verified via YouTube oEmbed (no video downloads).
# Series-only entries never imply an episode match.
PREVIEWS = {
    42592: {1: "y3O4p0JhNDI"},                # MBC 옛드
    69417: {None: "HHIobkNPJGg"},            # CJ ENM
    158955: {1: "IUswch2m58c", 5: "8XgPwAHJw_U"},  # KBS WORLD TV
    198240: {22: "dA7FoLCtPFo"},             # MBCdrama
}


def supplement(tid, result):
    if not result["stills"] and tid in TVMAZE_BACKGROUNDS:
        result["stills"] = [f"https://static.tvmaze.com/uploads/images/original_untouched/{TVMAZE_BACKGROUNDS[tid]}.jpg"]
    previews = []
    for ep, video in PREVIEWS.get(tid, {}).items():
        path = f"https://i.ytimg.com/vi/{video}/hqdefault.jpg"
        if ep:
            result["episodes"].setdefault(str(ep), path)
        previews.append(path)
    if not result["stills"]:
        result["stills"] = previews or list(result["episodes"].values())[:12]


def valid(path):
    return isinstance(path, str) and re.fullmatch(r"/[\w-]+\.(jpg|png|webp)", path)


def extract(data, reviewed=()):
    """Store paths only. Episode numbers in the source refer to season one."""
    episodes = {
        str(e["episode_number"]): e["still_path"]
        for e in (data.get("season/1") or {}).get("episodes", [])
        if e.get("episode_number") and valid(e.get("still_path"))
    }
    images = (data.get("images") or {}).get("backdrops", [])
    paths = [b.get("file_path") for b in images if not b.get("iso_639_1")]
    paths += [data.get("backdrop_path")] + [b.get("file_path") for b in images]
    # Preserve verified backdrops beyond the gallery limit, only if still listed.
    unique = list(dict.fromkeys(p for p in paths if valid(p)))
    return {
        "episodes": episodes,
        "stills": unique[:12] + [p for p in unique[12:] if p in reviewed],
        "poster": data.get("poster_path") if valid(data.get("poster_path")) else None,
    }


def fetch_details(base, key, tid, append):
    query = urllib.parse.urlencode({
        "path": f"/tv/{tid}", "language": "ko-KR",
        "append_to_response": append, "include_image_language": "null,ko,en,zh",
    })
    req = urllib.request.Request(f"{base}/functions/v1/tmdb?{query}",
                                 headers={"apikey": key, "Authorization": "Bearer " + key})
    for attempt in range(4):
        try:
            with urllib.request.urlopen(req, timeout=30) as res:
                data = json.load(res)
            if data.get("id") != tid:
                raise ValueError("Unexpected TMDB id")
            return data
        except (OSError, ValueError):
            if attempt == 3:
                raise
            time.sleep(2 ** attempt)


def fetch(base, key, tid, reviewed=()):
    return extract(fetch_details(base, key, tid, "images,season/1"), reviewed)


# Designated Survivor: 60 Days includes black episode title cards among stills.
TITLE_CARDS = {
    "/5IX274BtO6Rk3D5QdEbn7JvmR3K.jpg",
    "/3dRrDeI8N4jTlWjxdecdODda1cy.jpg",
    "/olVd6TGzYHn03mvcDM5Ugsnjo3L.jpg",
}


def episode_gallery(base, key, tid, numbers, cache, resume):
    """Read episode images independently of the one cover returned per episode."""
    path = cache / f"{tid}.episodes.json"
    saved = json.loads(path.read_text()) if resume and path.exists() else {}
    missing = sorted(numbers - saved.keys(), key=int)
    for offset in range(0, len(missing), 20):
        resources = {n: f"season/1/episode/{n}/images" for n in missing[offset:offset + 20]}
        data = fetch_details(base, key, tid, ",".join(resources.values()))
        for n, resource in resources.items():
            stills = (data.get(resource) or {}).get("stills")
            if isinstance(stills, list):
                saved[n] = list(dict.fromkeys(s["file_path"] for s in stills if valid(s.get("file_path"))))
    if missing:
        path.write_text(json.dumps(saved))
    # An omitted resource may be a transient error. Retry it on the next refresh.
    return {n: [p for p in saved[n] if p not in TITLE_CARDS]
            for n in sorted(numbers, key=int) if saved.get(n)}


FRAME_LIST = Path(__file__).with_name("data") / "kr_frames.json"


KDM_IMAGE = re.compile(r"https://kdramamap\.com/wp-content/uploads/kdramamap/scenes/([0-9]+)/\1_[0-9]+\.webp")


# These publications identify a work on the article, not in every image URL.
# Only reviewed articles may be referenced, never an arbitrary URL in a plan.
TRAVEL_ARTICLES = {
    65143: "descendants-of-the-sun-filming-locations-guide",
    66082: "another-miss-oh-filming-locations",
    68814: "strong-woman-do-bong-soon-filming-locations",
    70813: "fight-for-my-way-filming-locations-map",
    75820: "mr-sunshine-filming-locations",
    76662: "my-mister-filming-locations",
    78385: "something-in-the-rain-locations",
    79407: "life-on-mars-filming-locations-guide",
    83634: urllib.parse.quote("스페인-서울-배경의-알함브라-궁전의-추억-촬영지-41곳").lower(),
    89604: "one-spring-night-filming-locations-seoul-2",
    93405: "squid-game-seasons-1-2-3-filming-locations",
    94796: "crash-landing-on-you-filming-locations-guide",
    95484: "hot-stove-league-filming-locations-map",
    96162: "itaewon-class-filming-locations-guide",
    96462: "its-okay-to-not-be-okay-filming-locations-map",
    99494: "flower-of-evil-filming-locations-map",
    113240: "run-on-filming-locations-map",
    117376: "vincenzo-filming-locations",
    128883: "hometown-cha-cha-cha-pohang-filming-locations",
    129888: "twenty-five-twenty-one-filming-locations-map",
    131028: "thirty-nine-filming-locations-guide",
    135840: "our-blues-filming-locations",
    135897: "our-beloved-summer-filming-locations-map-suwon-jeonju",
    201852: "one-dollar-lawyer-filming-locations-guide",
}
# A single guide can show multiple places even within the same episode.
TRAVEL_SHOTS = {
    83634: {
        "kr-b21bc70a681c": "2025/08/15화-씨마크호텔.webp",
    },
    201852: {
        "kr-a5b3873d0773": "2026/06/1화-제일세탁소.webp",
        "kr-665310b2d870": "2026/06/1화-경희대학교-혜정박물관.webp",
        "kr-535401fbda42": "2026/06/3화-대림호프포차.webp",
    },
}
FLY_ARTICLES = {
    93846: "/2020/04/19/filming-location-the-king-eternal-monarch/",
    96462: "/2020/07/19/filming-location-its-okay-to-not-be-okay/",
    99047: "/2020/09/17/filming-location-record-of-youth/",
    94796: "/2020/03/26/filming-location-crash-landing-on-you/",
    83634: "/2019/01/03/filming-location-memories-of-alhambra/",
    83941: "/2018/11/30/filming-location-encounter-boyfriend/",
    75123: "/2017/12/30/filming-location-hwayugi-a-korean-odyessy/",
    73575: "/2017/10/09/filming-location-temperature-of-love-in-progress/",
    70649: "/2017/09/29/filming-location-while-you-were-sleeping/",
    66256: "/2016/09/19/filming-location-moonlight-drawn-by-clouds/",
    67018: "/2016/11/25/filming-location-legend-of-the-blue-sea/",
}
FILME_PLACES = {
    "kr-5b45785ab3d3": (119, "기타/구룡포 삼정섬"),
    "kr-180a90b5509e": (116, "8화/구룡포공원계단"),
}
TRAVEL_IMAGE = re.compile(
    r"https://traveltodrama\.com/wp-content/uploads/[0-9]{4}/[0-9]{2}/[A-Za-z0-9%._-]+\.webp")
FLY_IMAGE = re.compile(
    r"https://i0\.wp\.com/www\.flyhoneystars\.com/wp-content/uploads/[0-9]{4}/[0-9]{2}/"
    r"[A-Za-z0-9%._-]+\.(?:png|jpg)\?resize=[0-9]+%2C[0-9]+(?:&ssl=1)?")
FILME_IMAGE = re.compile(
    r"https://filme-p\.com/media/thumbnail/800/scenes/[A-Za-z0-9%/]+\.jpg\?v=[0-9]+")


# Some guides cover several shows, and Hospital Playlist has two guides.
CREATRIP_ARTICLES = {
    7431: {63767, 79434}, 9017: {76662}, 9029: {99048}, 9095: {84327},
    9216: {108284}, 9276: {108146}, 8756: {99047}, 9995: {108261},
    10051: {89641}, 10636: {96102}, 10847: {117376}, 10888: {116386},
    11022: {114118}, 11194: {126035}, 11360: {96102}, 11627: {128995},
    11824: {129478}, 12053: {129887}, 12068: {135897}, 12392: {154825},
    12393: {152511},
}
CREATRIP_TW_ARTICLES = {12391: 131028, 9907: 113965}
CREATRIP_JA_ARTICLES = {5332: 90447, 12390: 129888}
# MODULY uses a shared upload folder, so check the exact article and file per place.
MODULY_PLACES = {
    "kr-22f4edc091d2": (127527, "melancholia-ost-location",
                        "2024/01/B120213696_photogroup_1667984603241.jpg"),
    "kr-22f6f627bc22": (89410, "korea-search-www-location",
                        "2023/04/B120193082_photogroup_1667984550972.jpg"),
    "kr-3ca3504e7b73": (88783, "the-secret-life-location",
                        "2021/12/021.jpg"),
    "kr-ec5975cbf420": (66431, "beautiful-gongshim-location",
                        "2022/01/8431113.jpg"),
    "kr-cb2e153de417": (135157, "alchemy-of-souls-location",
                        "2022/08/%E3%82%B9%E3%82%AF%E3%83%AA%E3%83%BC%E3%83%B3%E3%82%B7%E3%83%A7%E3%83%83%E3%83%88-2022-08-05-16.54.40.jpg"),
    "kr-4e8abafc8b28": (135157, "alchemy-of-souls-location",
                        "2022/08/%E3%82%B9%E3%82%AF%E3%83%AA%E3%83%BC%E3%83%B3%E3%82%B7%E3%83%A7%E3%83%83%E3%83%88-2022-08-05-16.51.26.jpg"),
    "kr-ba74d2b689df": (96977, "when-the-weather-is-fine-location",
                        "2022/12/20200225_160232_9563.jpeg"),
    "kr-050d4c49d851": (116386, "doom-at-your-service-story-location",
                        "2022/12/9345743273s992.jpg"),
    "kr-42cebba6298a": (116386, "doom-at-your-service-story-location",
                        "2022/12/9345743273s994.jpg"),
    "kr-ffdc149d7c6c": (129473, "young-lady-and-gentleman-location",
                        "2023/02/BBSIMAGE_20210902074801_18c0eba1595357ed8b35261f8584f529.jpeg"),
    "kr-76f523004678": (129473, "young-lady-and-gentleman-location",
                        "2023/03/BBSIMAGE_20220123233234_bf38f803a2e701fe5f3d6e74f25b16c0.jpg"),
    "kr-5770d48ad9e9": (108284, "tale-of-the-nine-tailed-location",
                        "2023/10/957UPMGXT1P7HBKTWYUH-scaled.jpg"),
}


CREATRIP_IMAGE = re.compile(
    r"https://cf\.creatrip\.com/original/blog/([1-9][0-9]{3,4})/(?:[a-z0-9]{32}|[0-9]{14})\.(?:png|jpg)")


PANEL_REVIEWS = json.loads((Path(__file__).parent / "data/kr_panel_reviews.json").read_text())


def panel_key(frame):
    return f"{frame['tmdb']}:{frame.get('episode')}:{frame['slug']}"


def separate_panels(first, second):
    """One article image may contain different shots of adjacent places."""
    for field in ("path", "tmdb", "image_sha256", "scene_source", "source_size"):
        if first.get(field) != second.get(field):
            return False
    if "panel" not in first or "panel" not in second:
        return False
    x, y, w, h = first["panel"]
    a, b, c, d = second["panel"]
    return x + w <= a or a + c <= x or y + h <= b or b + d <= y


def panel_signature(frame):
    """Pin the source, exact panel and its place together after visual review."""
    fields = ("tmdb", "episode", "slug", "source_row", "scene_source", "path",
              "image_sha256", "source_size", "panel")
    if "comparison" in frame:
        fields += ("frame_episode", "comparison")
    payload = json.dumps([frame.get(key) for key in fields], separators=(",", ":"))
    return hashlib.sha256(payload.encode()).hexdigest()


# An episode recap is evidence only for that series and episode. Each shot
# must also pass the signed-off image/region and government row checks.
RECAP_SLUGS = {
    70440: "tunnel", 94796: "crash-landing-on-you", 67391: "the-k2",
    67084: "cinderella-and-four-knights", 64320: "oh-my-venus",
    116386: "doom-at-your-service", 117376: "vincenzo",
    108284: "tale-of-the-nine-tailed", 92911: "melting-me-softly",
    88463: "arthdal-chronicles", 85220: "romance-is-a-bonus-book",
    74076: "mad-dog", 85404: "touch-your-heart", 75123: "hwayugi",
}


def recap_matches(frame, page):
    tid, episode, image = frame["tmdb"], frame.get("episode"), frame["path"]
    if not episode:
        return False
    date = r"/[0-9]{4}/[0-9]{2}/[0-9]{2}/"
    if tid == 89410:
        return bool(re.fullmatch(r"https://dramacurrent\.com" + date
                                 + rf"recap-search-?www-episode-{episode}/", page)
                    and re.fullmatch(r"https://(?:i[0-2]\.wp\.com/)?dramacurrent\.com/"
                                     r"wp-content/uploads/[0-9]{4}/[0-9]{2}/Screenshot_[\w.-]+"
                                     r"\.jpg(?:\?fit=\d+%2C\d+(?:&ssl=1)?)?", image))
    if (tid, episode) == (67084, 4):
        # The second post for episode 4 has a numeric WordPress suffix.
        return (page == "https://kjtamusings.wordpress.com/2016/08/21/"
                "cinderella-and-four-knights-episode-4-2/"
                and image.startswith("https://kjtamusings.wordpress.com/wp-content/uploads/"))
    series = RECAP_SLUGS.get(tid)
    return bool(series and re.fullmatch(r"https://kjtamusings\.wordpress\.com" + date
                                        + rf"{series}-episode-{episode}(?:-recap)?/", page)
                and image.startswith("https://kjtamusings.wordpress.com/wp-content/uploads/"))


# Only the reviewed drama-place pair may use a Kversal scene. Some guide
# entries point to a different series' image even on the correct drama page.
KVERSAL_SCENES = {
    "kr-10f282257eef": (63767, 11012, "29a506e7-70fa-4a61-8ea1-ba1bda2a7834"),
    "kr-9cd641d91449": (79434, 11320, "bbf140d5-f929-4188-941f-e1a6c2f1357a"),
    "kr-bc03d857192f": (79434, 11320, "9846ccf5-2819-44a6-9949-18d129f0f62e"),
    "kr-184458ca1752": (94796, 11629, "f7665cbd-6a13-475f-ab28-e43593f130a0"),
}


SERIES_REVIEWS = {
    128883: ("2021/11/28/review-hometown-cha-cha-cha", "Hometown-Cha-Cha-Cha"),
    127527: ("2021/12/30/dropped-melancholia", "Melancholia"),
    104735: ("2020/11/13/review-into-the-ring-memorials", "Into-The-Ring"),
    89604: ("2019/07/25/review-one-spring-night", "one-spring-night"),
    82298: ("2018/12/04/review-fox-bride-star-where-stars-land", "fox-bride-star"),
    68814: ("2018/02/20/review-strong-woman-do-bong-soon", "strong-woman-do-bong-soon"),
    116386: ("2021/07/08/dropped-doom-at-your-service", "Doom-At-Your-Service"),
    128995: ("2021/12/11/review-yumis-cells", "Yumis-Cells"),
    96102: ("2020/07/16/review-hospital-playlist", "hospital-playlist"),
}


def series_guide_matches(frame, page):
    path, tid = frame["path"], frame["tmdb"]
    if path.startswith("https://image.idntimes.com/"):
        # A travel roundup may mix shows, production stills and tourist photos.
        # Only accept the reviewed article, image, place and crop together.
        return bool(page == frame.get("scene_source")
                    and re.fullmatch(r"https://www\.idntimes\.com/(?:travel/destination|korea/kdrama)/"
                                     r"[a-z0-9-]+", page)
                    and re.fullmatch(r"https://image\.idntimes\.com/post/20\d{6}/"
                                     r"[a-zA-Z0-9_-]+\.(?:jpe?g|png|webp)", path)
                    and PANEL_REVIEWS.get(panel_key(frame)) == panel_signature(frame))
    if path.startswith("https://img.kversal.com/"):
        scene = KVERSAL_SCENES.get(frame["slug"])
        return bool(scene and tid == scene[0] and frame.get("scene_address")
                    and page == f"https://kversal.com/en/dramas/{scene[1]}"
                    and re.fullmatch(r"https://img\.kversal\.com/drama-places/"
                                     + scene[2] + r"-[0-9]{13}\.webp", path))
    if path.startswith("https://lynnjourney.com/"):
        guide = {96462: "itsokaytonotbeokay", 93846: "the-king-eternal-monarch"}.get(tid)
        return bool(guide and page == f"https://lynnjourney.com/{guide}/"
                    and re.fullmatch(r"https://lynnjourney\.com/wp-content/uploads/"
                                     r"2020/(?:05|07)/[\w-]+\.jpg", path))
    review = SERIES_REVIEWS.get(tid)
    return bool(review and page == f"https://thefangirlverdict.com/{review[0]}/"
                and re.fullmatch(r"https://(?:i[0-2]\.wp\.com/)?thefangirlverdict\.com/"
                                 r"wp-content/uploads/20\d\d/\d\d/" + re.escape(review[1])
                                 + r"-\d+\.(?:jpe?g|png)(?:\?resize=\d+%2C\d+&ssl=1)?", path))



# Each entry still requires a signed, in-bounds crop and a government row.
# Keep the article and its image host together, including shared CDNs.
COMPARISON_HOSTS = {
    "ameblo.jp": "stat.ameba.jp",
    "managerhyung.blogspot.com": "blogger.googleusercontent.com",
    "ififollowme.blogspot.com": "blogger.googleusercontent.com",
    "judyer.com": "img.judyer.com",
    "archidrama.wordpress.com": "archidrama.wordpress.com",
    "news.nate.com": "thumbnews.nateimg.co.kr",
    "www.starnewskorea.com": "image.starnewskorea.com",
    "creatrip.com": "cf.creatrip.com",
    "pinhuang05.pixnet.net": "pimg.1px.tw",
    "dramachroniclesblog.wordpress.com": "dramachroniclesblog.wordpress.com",
    "travelwithkarla.com": "i0.wp.com",
    "www.flyhoneystars.com": "i0.wp.com",
    "takabone.fc2.net": "blog-imgs-140.fc2.com",
    "www.flickr.com": "live.staticflickr.com",
    "koreandramalocation.com": "koreandramalocation.com",
    "koreatravelart.wordpress.com": "koreatravelart.wordpress.com",
    "www.hellokpop.com": "www.hellokpop.com",
    "www.mcst.go.kr": "www.mcst.go.kr",
    "sukimamalife.com": "sukimamalife.com",
    "paekhyangha.com": "paekhyangha.com",
}


def comparison_matches(frame, page):
    proof = frame.get("comparison")
    if not isinstance(proof, dict) or page != frame.get("scene_source"):
        return False
    article, image, real = map(urllib.parse.urlsplit, (page, frame["path"], proof.get("page", "")))
    episode = frame.get("frame_episode")
    if proof.get("sha256") == frame.get("image_sha256"):
        # A single diptych is valid only if the real-world photo is separate.
        rect = proof.get("panel")
        if (not isinstance(rect, list) or len(rect) != 4
                or any(type(v) is not int or v < 0 for v in rect)):
            return False
        x, y, w, h = rect
        if (not w or not h or x + w > frame["source_size"][0] or y + h > frame["source_size"][1]
                or not separate_panels(frame, dict(frame, panel=rect))):
            return False
    return (all(u.scheme == "https" and u.netloc for u in (article, image, real))
            and COMPARISON_HOSTS.get(article.netloc) == image.netloc
            and (frame["episode"] is None or episode == frame["episode"])
            and (episode is None or type(episode) is int and episode > 0)
            and bool(re.fullmatch(r"[0-9a-f]{64}", proof.get("sha256", ""))))


def reviewed_panel(frame, page):
    image = frame["path"]
    panel, size = frame.get("panel"), frame.get("source_size")
    if (not isinstance(panel, list) or len(panel) != 4
            or not isinstance(size, list) or len(size) != 2
            or any(type(v) is not int or v < 0 for v in panel + size)):
        return False
    if "comparison" in frame:
        if not comparison_matches(frame, page):
            return False
    elif not (recap_matches(frame, page)
            or series_guide_matches(frame, page)
            or (page.startswith("https://koreatravelart.wordpress.com/")
             and image.startswith("https://koreatravelart.wordpress.com/wp-content/uploads/"))
            or (page.startswith("https://lilytogo.com/post-")
                and image.startswith("https://lilytogo.com/wp-content/uploads/pixnet/"))):
        return False
    x, y, w, h = panel
    return (w > 0 and h > 0 and x + w <= size[0] and y + h <= size[1]
            and size[0] * size[1] <= 16_000_000 and "#" not in image
            and PANEL_REVIEWS.get(panel_key(frame)) == panel_signature(frame))


def reference_url(frame):
    if "panel" not in frame:
        return frame["path"]
    rect = ",".join(map(str, frame["panel"]))
    return f"{frame['path']}#xywh=pixel:{rect}&sha256={frame['image_sha256']}"


def article_matches(frame, page):
    tid, path = frame["tmdb"], frame["path"]
    if "panel" in frame or "source_size" in frame:
        return reviewed_panel(frame, page)
    if path.startswith("https://kasioda.com/"):
        match = MODULY_PLACES.get(frame["slug"])
        return (match is not None and tid == match[0]
                and page == f"https://kasioda.com/drama/{match[1]}/"
                and path == f"https://kasioda.com/wp-content/uploads/{match[2]}")
    if match := CREATRIP_IMAGE.fullmatch(path):
        if int(match[1]) in CREATRIP_TW_ARTICLES:
            return (tid == CREATRIP_TW_ARTICLES[int(match[1])]
                    and page == f"https://creatrip.com/zh-TW/blog/{match[1]}")
        if int(match[1]) in CREATRIP_JA_ARTICLES:
            return (tid == CREATRIP_JA_ARTICLES[int(match[1])]
                    and page == f"https://creatrip.com/ja/blog/{match[1]}")
        return (tid in CREATRIP_ARTICLES.get(int(match[1]), ())
                and page == f"https://creatrip.com/en/blog/{match[1]}")
    if TRAVEL_IMAGE.fullmatch(path):
        article = TRAVEL_ARTICLES.get(tid)
        if tid in TRAVEL_SHOTS:
            shot = TRAVEL_SHOTS[tid].get(frame["slug"])
            if not shot or path != "https://traveltodrama.com/wp-content/uploads/" + urllib.parse.quote(shot):
                return False
        return article and page == f"https://traveltodrama.com/{article}/"
    if FLY_IMAGE.fullmatch(path):
        article = FLY_ARTICLES.get(tid)
        return article and page == f"https://www.flyhoneystars.com{article}"
    if FILME_IMAGE.fullmatch(path) and tid == 93097 and frame["slug"] in FILME_PLACES:
        place_id, scene = FILME_PLACES[frame["slug"]]
        return (page == f"https://filme-p.com/places/{place_id}"
                and urllib.parse.unquote(urllib.parse.urlsplit(path).path) ==
                f"/media/thumbnail/800/scenes/동백꽃 필 무렵/{scene}.jpg")
    return False


def original_url(path):
    return path if path.startswith("https://") else "https://image.tmdb.org/t/p/original" + path


def location_page(frame):
    """Allow only a reviewed scene image with its matching public place record."""
    if frame.get("pending_review"):
        # Review state belongs in the catalog, not in translated camera hints.
        # Crops are pinned even when the camera angle is still under review.
        page = frame.get("scene_source", "")
        panel = frame.get("panel")
        size = frame.get("source_size")
        if panel is not None or size is not None:
            if (not isinstance(panel, list) or len(panel) != 4
                    or not isinstance(size, list) or len(size) != 2
                    or any(type(n) is not int or n < 0 for n in panel + size)
                    or not panel[2] or not panel[3] or size[0] * size[1] > 16_000_000
                    or panel[0] + panel[2] > size[0] or panel[1] + panel[3] > size[1]
                    or PANEL_REVIEWS.get(panel_key(frame)) != panel_signature(frame)):
                raise ValueError(f"Invalid pending crop: {frame['slug']}")
        if (not frame["path"].startswith("https://") or "#" in frame["path"]
                or not page.startswith("https://") or frame.get("aliases")
                or not frame.get("scene_place") or not frame.get("source_row")
                or not re.fullmatch(r"[0-9a-f]{64}", frame.get("image_sha256", ""))
                or not frame.get("zh") or not frame.get("en")):
            raise ValueError(f"Invalid pending reference: {frame['slug']}")
        return page
    match = KDM_IMAGE.fullmatch(frame["path"])
    page = frame.get("scene_source", "")
    if ("panel" in frame or "source_size" in frame) and (match or not page):
        raise ValueError(f"Invalid panel source: {frame['slug']}")
    if not match:
        if not frame["path"].startswith("https://"):
            return None
        if (not article_matches(frame, page) or not frame.get("scene_place")
                or not frame.get("source_row") or frame.get("aliases")
                or not re.fullmatch(r"[0-9a-f]{64}", frame.get("image_sha256", ""))):
            raise ValueError(f"Invalid article reference: {frame['slug']}")
        return page
    # Some long WordPress slugs were truncated before their numeric suffix.
    short = {"897": "카페돔바니", "900": "자유공원공", "907": "몽마르뜨언", "908": "블랑제메종"}.get(match[1])
    verified_short = (short and frame.get("tmdb") == 116386 and
                      urllib.parse.unquote(page) ==
                      f"https://kdramamap.com/location/어느날우리집현관으로멸망이들어왔다-{short}/")
    verified = re.fullmatch(r"https://kdramamap\.com/location/[a-zA-Z0-9%._-]+-" + match[1] + r"/", page)
    if (not (verified or verified_short)
            or not frame.get("scene_address") or not frame.get("scene_place")
            or not frame.get("source_row") or frame.get("aliases")):
        raise ValueError(f"Missing or mismatched location source: {frame['slug']}")
    return page


def verify_article_images(directory, frames):
    """Check downloaded article previews against the exact files reviewed."""
    for frame in frames:
        location_page(frame)
        digest = frame.get("image_sha256")
        if not digest:
            continue
        if not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise ValueError(f"Invalid image hash: {frame['slug']}")
        path = directory / (digest + ".img")
        if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
            raise ValueError(f"Missing or changed preview for {frame['slug']}: {path}")


def verify_location_rows(path, scenes, frames):
    """Catch references to another series or branch in the Korean public dataset."""
    by_key = {scene_key(row): row for row in scenes}
    expected = {}
    for frame in frames:
        if not location_page(frame) and not frame.get("source_row"):
            continue
        tid, ep, slug = guide_key(frame)
        key = (tid, frame.get("base_episode", ep), slug)
        number = str(frame["source_row"])
        if key not in by_key or number in expected:
            raise ValueError(f"Missing scene or reused source row: {key} / {number}")
        scene = by_key[key]
        if scene["kr_locations"].get("name_ko") != frame["location"]:
            raise ValueError(f"Location changed at source row {number}")
        expected[number] = (scene["dramas"]["title"], frame["location"], scene["scene_description"])
    with path.open(encoding="cp949", newline="") as source:
        for row in csv.reader(source):
            if row and row[0] in expected:
                if tuple(row[i].strip() for i in (2, 3, 5)) != expected.pop(row[0]):
                    raise ValueError(f"Drama, location or description changed at source row {row[0]}")
    if expected:
        raise ValueError(f"Missing source rows: {sorted(expected)}")


def attach_frames(index, scenes, frames):
    """Bind only reviewed files. A replacement episode thumbnail must be reviewed again."""
    from collections import Counter
    keys = Counter((r["dramas"]["tmdb_id"], r["episode_number"], r["kr_locations"]["slug"])
                   for r in scenes)
    names = {scene_key(row): row["kr_locations"].get("name_ko") for row in scenes}
    seen = set()
    hashes = {}
    for f in frames:
        tid, ep, slug, path = f["tmdb"], f["episode"], f["slug"], f["path"]
        entry = index[str(tid)]
        key = f"{ep if ep is not None else '-'}:{slug}"
        if not slug or keys[tid, ep, slug] != 1:
            raise ValueError(f"Missing or ambiguous scene: {tid} {key}")
        target = entry.setdefault("frames", {})
        if (path in seen and "panel" not in f) or key in target:
            raise ValueError(f"Duplicate scene or image: {tid} {key}")
        page = location_page(f)
        if page:
            if not f.get("location") or f["location"] != names[tid, ep, slug]:
                raise ValueError(f"Location name changed: {tid} {key}")
            if digest := f.get("image_sha256"):
                previous = hashes.setdefault(digest, [])
                if ((path in seen and not previous)
                        or any(not separate_panels(other, f) for other in previous)):
                    raise ValueError(f"Reused image content: {tid} {key}")
                previous.append(f)
            target[key] = dict(path=reference_url(f), zh=f["zh"], en=f["en"], locationPage=page)
            if f.get("pending_review"):
                target[key]["pendingReview"] = True
            seen.add(path)
            continue
        episode_paths = entry.get("episodeStills", {}).get(str(ep), []) if ep is not None else []
        if not valid(path) or not (path in entry["stills"] or path in episode_paths or
                                    ep is not None and entry["episodes"].get(str(ep)) == path):
            raise ValueError(f"Review changed image: {tid} {key}")
        seen.add(path)
        target[key] = {k: f[k] for k in ("path", "zh", "en")}
        # A second encoding of the same shot must not become an unrelated
        # location's episode preview, or be approved as another camera frame.
        for alias in f.get("aliases", []):
            if (not valid(alias) or alias in seen or
                    (alias not in entry["stills"] and alias not in entry["episodes"].values()
                     and alias not in episode_paths)):
                raise ValueError(f"Duplicate or unknown alias: {tid} {key}")
            seen.add(alias)
            target[key].setdefault("aliases", []).append(alias)


PLACE_IMAGE = re.compile(
    r"https://(?:tong\.visitkorea\.or\.kr/cms/resource(?:_photo)?/\d+/[\w.-]+\.(?:png|jpe?g|bmp)"
    r"|thumb\.wikimedia\.org/wikipedia/commons/thumb/[a-f0-9]/[a-f0-9]{2}/"
    r"(?P<file>[\w%.~-]+\.jpe?g)/\d{2,4}px-(?P=file)"
    r"\?utm_source=ko\.wikipedia\.org&utm_campaign=parser&utm_content=thumbnail"
    r"|(?:koreandramalocation\.com|kasioda\.com)/wp-content/uploads/[\w%./-]+\.(?:png|jpe?g|webp)"
    r"|stat\.ameba\.jp/user_images/[\w./-]+\.(?:png|jpe?g|webp)(?:\?caw=\d{2,4})?)", re.I)


def attach_place_photos(index, scenes, photos):
    """Keep on-site photos distinct from drama frames, even at shared locations."""
    for entry in index.values():
        entry.pop("placePhotos", None)
        entry.pop("placePhotoNames", None)
    matched = set()
    for row in scenes:
        tid, _, slug = scene_key(row)
        if slug not in photos:
            continue
        photo = photos[slug]
        if (photo["place"] != row["kr_locations"]["name_ko"]
                or not PLACE_IMAGE.fullmatch(photo["url"])
                or not photo.get("source", "").startswith("https://")
                or not re.fullmatch(r"[a-f0-9]{64}", photo["sha256"])):
            raise ValueError(f"Invalid place photo: {slug}")
        index[str(tid)].setdefault("placePhotos", {})[slug] = photo["url"]
        if photo.get("context_name"):
            index[str(tid)].setdefault("placePhotoNames", {})[slug] = photo["context_name"]
        matched.add(slug)
    if matched != set(photos):
        raise ValueError(f"Missing locations for photos: {set(photos) - matched}")


def explore_catalog(scenes, index):
    """Homepage snapshot. Count places once, even when multiple episodes use them."""
    works, places, reviewed = {}, {}, []
    for row in scenes:
        drama, loc, ep = row["dramas"], row["kr_locations"], row["episode_number"]
        tid, slug = str(drama["tmdb_id"]), loc["slug"]
        works[tid] = {
            "name": drama.get("translated_title") or drama["title"],
            "original": drama.get("original_title") or drama["title"],
            "slug": drama["slug"],
        }
        places.setdefault(tid, set()).add(slug)
        if f"{ep if ep is not None else '-'}:{slug}" in index[tid].get("frames", {}):
            if not loc.get("id"):
                raise ValueError(f"Missing location ID for {slug}. Refresh the scene fixture.")
            reviewed.append({
                "episode_number": ep,
                "dramas": {"tmdb_id": drama["tmdb_id"], "title": works[tid]["name"]},
                "kr_locations": {k: loc[k] for k in (
                    "id", "slug", "name", "name_ko", "name_en", "latitude", "longitude",
                    "region", "city", "address_ko", "category") if loc.get(k) is not None},
            })
    for tid, work in works.items():
        work["count"] = len(places[tid])
    return {"works": works, "reviewed": reviewed}


def write_explore_catalog(scenes, index):
    data = explore_catalog(scenes, index)
    STILL_INDEX.with_name("kr_explore.json").write_text(
        json.dumps(data, ensure_ascii=False, sort_keys=True, separators=(",", ":")) + "\n",
        encoding="utf-8",
    )


def write_audit(path, scenes, frames, guides):
    """Keep unpaired rows visible to reviewers, without treating gallery art as proof."""
    by_scene = {guide_key(f): f for f in frames}
    descriptions = {scene_key(r): r.get("scene_description") for r in scenes}
    sources = {guide_key(g): g["url"] for g in guides}
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8-sig", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["作品", "TMDB", "集数", "地点", "韩文名", "地点标识", "匹配状态",
                         "官方介绍", "核对来源", "来源行号", "同机位原图", "辅助核对来源",
                         "取景说明原文", "集数依据"])
        for row in scenes:
            tid, ep, slug = key = scene_key(row)
            frame = by_scene.get(key, {})
            guide = sources.get(key, "")
            work, loc = row["dramas"], row["kr_locations"]
            state = "同机位" if frame else ("有官方介绍，缺对应画面" if guide else "待匹配")
            if frame and location_page(frame):
                state = "同剧同地点，集数见取景记录"
            if frame.get("promotional"):
                state = "同地点宣传照"
            origin = ("未标注" if ep is None else "原文补录" if row.get("recovered_episode")
                      else "增补场景" if row.get("drama_supplement") else "原记录")
            writer.writerow([work.get("translated_title") or work["title"], tid, ep, loc["name"],
                             loc.get("name_ko"), slug, state, guide, frame.get("source"),
                             frame.get("source_row"),
                             original_url(frame["path"]) if frame else "",
                             frame.get("scene_source"),
                             descriptions.get((tid, frame.get("base_episode", ep), slug)), origin])


def write_location_conflicts(path, scenes, frames):
    """Flag possible aliases and copied descriptions. Never transfer a frame."""
    from itertools import combinations
    covered = {f["slug"] for f in frames}
    groups = {}
    for row in scenes:
        tid, _, slug = scene_key(row)
        loc = row["kr_locations"]
        address = " ".join((loc.get("address_ko") or "").split())
        text = re.sub(r"\W+", "", row.get("scene_description") or "")
        if address:
            groups.setdefault((tid, "同址异名", address), []).append((slug, row, text))
        if len(text) >= 24:
            groups.setdefault((tid, "异址说明重合", text[:24]), []).append((slug, row, text))
    seen = set()
    with path.open("w", encoding="utf-8-sig", newline="") as out:
        writer = csv.writer(out)
        columns = ["地点标识", "韩文地点", "地址", "集数", "取景说明", "地点已有图"]
        writer.writerow(["线索", "作品", "TMDB"] + [c + i for i in "AB" for c in columns])
        for (tid, reason, _), group in groups.items():
            for (a, left, x), (b, right, y) in combinations(group, 2):
                pair = tid, frozenset((a, b))
                if a == b or pair in seen or {a, b} <= covered:
                    continue
                if reason == "异址说明重合":
                    addresses = {" ".join((r["kr_locations"].get("address_ko") or "").split())
                                 for r in (left, right)}
                    if len(addresses) < 2 or "" in addresses or not (x.startswith(y) or y.startswith(x)):
                        continue
                seen.add(pair)
                work = left["dramas"]
                values = [reason, work.get("translated_title") or work["title"], tid]
                for slug, row in ((a, left), (b, right)):
                    loc = row["kr_locations"]
                    values.extend([slug, loc.get("name_ko"), loc.get("address_ko"), row["episode_number"],
                                   row.get("scene_description"), "是" if slug in covered else "否"])
                writer.writerow(values)


def write_locations(path, scenes, frames):
    """One audit record per map pin, with separate reasons for missing references."""
    reviewed = {guide_key(f): f for f in frames}
    names = json.loads(FRAME_LIST.with_name("place_names_zh.json").read_text(encoding="utf-8"))
    places = {}
    for row in scenes:
        places.setdefault(row["kr_locations"]["slug"], []).append(row)
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("w", encoding="utf-8-sig", newline="") as out:
        writer = csv.writer(out)
        writer.writerow(["地点标识", "地点", "韩文名", "韩文地址", "匹配状态", "作品和集数",
                         "同机位画面数", "已匹配作品和集数", "核对来源", "同机位原图", "其中宣传照数"])
        for slug, rows in places.items():
            loc = rows[0]["kr_locations"]
            name = loc["name"]
            if name == loc.get("name_ko"):
                name = names.get(name, name)
            titles, hits = [], []
            for row in rows:
                drama, ep = row["dramas"], row["episode_number"]
                label = drama.get("translated_title") or drama["title"]
                if ep is not None:
                    label += f" EP {ep}"
                titles.append(label)
                if frame := reviewed.get(scene_key(row)):
                    hits.append((label, frame))
            status = "已匹配" if hits else ("待核对画面" if any(r["episode_number"] for r in rows)
                                           else "缺集数及画面")
            promos = sum(bool(f.get("promotional")) for _, f in hits)
            if promos and promos == len(hits):
                status = "仅同地点宣传照"
            writer.writerow([slug, name, loc.get("name_ko"), loc.get("address_ko"), status,
                             " / ".join(titles), len(hits), " / ".join(t for t, _ in hits),
                             " ".join(f.get("scene_source", f["source"]) for _, f in hits),
                             " ".join(original_url(f["path"]) for _, f in hits),
                             promos])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--fixture", type=Path)
    parser.add_argument("--source-csv", type=Path, help="Verify location frames against media_locations.csv")
    parser.add_argument("--article-images", type=Path, help="Verify article previews in a local folder of <sha256>.img files")
    parser.add_argument("--audit", type=Path, help="Write scene coverage and sources to a CSV file")
    parser.add_argument("--resume", action="store_true", help="Reuse already fetched entries in out/kr_stills/")
    opts = parser.parse_args()
    base, key = credentials()
    data = json.loads(opts.fixture.read_text()) if opts.fixture else load_remote(base, key)
    guides = read_guides()
    frames = json.loads(FRAME_LIST.read_text(encoding="utf-8"))
    if opts.article_images:
        verify_article_images(opts.article_images, frames)
    pinned = {guide_key(g) for g in frames + guides}
    rows = recover_episodes(data["scenes"], pinned)
    if opts.source_csv:
        verify_location_rows(opts.source_csv, rows, frames)
    print(sum(bool(r.get("recovered_episode")) for r in rows), "episode numbers recovered")
    data["scenes"] = add_scenes(rows, guides + scene_supplements(frames))
    ids = sorted({r["dramas"]["tmdb_id"] for r in data["scenes"]})
    cache = Path("out/kr_stills")
    cache.mkdir(parents=True, exist_ok=True)

    reviewed = {tid: set() for tid in ids}
    for f in frames:
        reviewed[f["tmdb"]].update([f["path"], *f.get("aliases", [])])

    def entry(work):
        tid = ARTWORK_IDS.get(work, work)
        path = cache / f"{tid}.json"
        if opts.resume and path.exists():
            result = json.loads(path.read_text())
        else:
            result = fetch(base, key, tid, reviewed[work])
            path.write_text(json.dumps(result))
        gallery = episode_gallery(base, key, tid, needed[work], cache, opts.resume)
        extra = {n: [p for p in paths if p != result["episodes"].get(n)]
                 for n, paths in gallery.items()}
        if any(extra.values()):
            result["episodeStills"] = {n: v for n, v in extra.items() if v}
        return result

    needed = {tid: set() for tid in ids}
    for row in data["scenes"]:
        if row.get("episode_number"):
            needed[row["dramas"]["tmdb_id"]].add(str(row["episode_number"]))
    index = {}
    with ThreadPoolExecutor(max_workers=6) as pool:
        for tid, result in zip(ids, pool.map(entry, ids)):
            # Keep only referenced episodes and a small selection for undated scenes.
            supplement(tid, result)
            result["episodes"] = {k: v for k, v in result["episodes"].items() if k in needed[tid]}
            index[str(tid)] = result
            if len(index) % 100 == 0:
                print(len(index), "/", len(ids), flush=True)
    if not index:
        raise ValueError("No verified dramas")
    missing = [i for i, d in index.items() if not d["stills"] and not d["poster"]]
    if missing:
        raise ValueError(f"Missing artwork for TMDB ids {missing}")
    attach_frames(index, data["scenes"], frames)
    attach_place_photos(index, data["scenes"], json.loads(
        FRAME_LIST.with_name("kr_place_photos.json").read_text(encoding="utf-8")))
    attach_guides(index, data["scenes"], guides)
    if opts.audit:
        write_audit(opts.audit, data["scenes"], frames, guides)
        write_locations(opts.audit.with_name(opts.audit.stem + "_locations.csv"), data["scenes"], frames)
        write_location_conflicts(opts.audit.with_name(opts.audit.stem + "_conflicts.csv"), data["scenes"], frames)
    print(len(frames), "reviewed frames,", len({f["slug"] for f in frames}), "locations")
    STILL_INDEX.parent.mkdir(exist_ok=True)
    write_explore_catalog(data["scenes"], index)
    STILL_INDEX.write_text("{\n" + ",\n".join(
        f'  "{tid}":' + json.dumps(item, ensure_ascii=False, separators=(",", ":")) for tid, item in index.items()
    ) + "\n}\n")
    print(len(index), "series,", sum(len(d["episodes"]) for d in index.values()), "episode covers,",
          sum(len(images) for d in index.values() for images in d.get("episodeStills", {}).values()),
          "additional episode stills")
    print("Poster only or missing:", [i for i, d in index.items() if not d["episodes"] and not d["stills"]])


if __name__ == "__main__":
    main()
