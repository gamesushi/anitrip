"""Offline checks for the shared series/episode index and SEO rendering."""
import csv
import hashlib
import json
import sys
import tempfile
import unittest
from unittest.mock import patch
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import gen_kdrama_seo as seo
import kr_stills
import kr_location_guides as guides


class StillTests(unittest.TestCase):
    def test_commons_thumbnail_must_match_original(self):
        url = ("https://thumb.wikimedia.org/wikipedia/commons/thumb/f/f7/"
               "A%26B.jpg/960px-A%26B.jpg?utm_source=ko.wikipedia.org"
               "&utm_campaign=parser&utm_content=thumbnail")
        self.assertTrue(kr_stills.PLACE_IMAGE.fullmatch(url))
        for bad in [url.replace("px-A", "px-C"), url.replace(".org/", ".org.invalid/"),
                    url.replace("commons/", "commons/archive/"), url + "&other=1"]:
            self.assertIsNone(kr_stills.PLACE_IMAGE.fullmatch(bad))

    def test_display_photo_is_never_a_frame(self):
        photo = dict(place="Park", context_name="Museum", sha256="a" * 64,
                     source="https://ameblo.jp/example/",
                     url="https://stat.ameba.jp/user_images/20221201/file.jpg?caw=800")
        row = dict(dramas={"tmdb_id": 12}, episode_number=2,
                   kr_locations={"name_ko": "Park", "slug": "park"})
        index = {"12": {}}
        kr_stills.attach_place_photos(index, [row], {"park": photo})
        self.assertEqual(index["12"], {"placePhotos": {"park": photo["url"]},
                                      "placePhotoNames": {"park": "Museum"}})
        for change in [dict(place="Other"), dict(sha256="wrong"),
                       dict(url="https://stat.ameba.jp.invalid/user_images/123.jpg")]:
            with self.assertRaises(ValueError):
                kr_stills.attach_place_photos(index, [row], {"park": dict(photo, **change)})
        kr_stills.attach_place_photos(index, [row], {})
        self.assertEqual(index["12"], {})

    def test_location_comparisons_pin_both_images_and_episode(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        pairs = [f for f in frames if "comparison" in f]
        self.assertTrue(pairs)
        for frame in pairs:
            self.assertEqual(kr_stills.location_page(frame), frame["scene_source"])
        diptych = next(f for f in pairs if f["comparison"]["sha256"] == f["image_sha256"])
        proof = diptych["comparison"]
        for change in (dict(panel=diptych["panel"]), dict(panel=[0, 0, 99999, 1]),
                       dict(panel=None), dict(page="http://example.org")):
            bad = dict(diptych, comparison=dict(proof, **change))
            self.assertFalse(kr_stills.comparison_matches(bad, bad["scene_source"]))
        frame = next(f for f in pairs if f["episode"] is not None)
        for change in (dict(frame_episode=frame["episode"] + 1),
                       dict(comparison=dict(frame["comparison"], sha256="a" * 64)),
                       dict(scene_source="https://example.org/drama")):
            with self.assertRaises(ValueError):
                kr_stills.location_page(dict(frame, **change))

    def test_address_and_copied_text_are_only_review_leads(self):
        def row(slug, address, desc, tid=1):
            return dict(dramas=dict(tmdb_id=tid, title="show"), episode_number=1,
                        kr_locations=dict(slug=slug, address_ko=address, name_ko=slug),
                        scene_description=desc)

        text = "A long description where two people are standing on a bridge."
        records = [row("bridge", "A 1", text), row("bridge", "A 1", text),
                   row("station", "B 1", text + " A rainbow appears."),
                   row("cafe", "A   1", "Inside"), row("other", "A 1", text, tid=2),
                   row("different", "C 1", text[:32] + "a different scene"),
                   row("covered", "A 1", "Inside a shop")]
        frames = [{"slug": "bridge"}, {"slug": "covered"}]
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "conflicts.csv"
            kr_stills.write_location_conflicts(path, records, frames)
            with path.open(encoding="utf-8-sig") as f:
                hits = list(csv.DictReader(f))
        self.assertEqual(len(hits), 3)
        self.assertEqual([(h["地点标识A"], h["地点标识B"]) for h in hits
                          if h["线索"] == "异址说明重合"], [("bridge", "station")])
        self.assertEqual(frames, [{"slug": "bridge"}, {"slug": "covered"}])

    def test_recap_requires_the_reviewed_series_episode_and_image(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        recaps = [f for f in frames if "panel" in f and
                  ("dramacurrent.com/" in f["path"] or "kjtamusings.wordpress.com/" in f["path"])]
        self.assertTrue(recaps)
        for f in recaps:
            page = f["scene_source"]
            if f.get("pending_review"):
                self.assertEqual(kr_stills.location_page(f), page)
                # The source's episode can be known even when the DB row is unnumbered.
                f = dict(f, episode=f["frame_episode"])
            self.assertTrue(kr_stills.recap_matches(f, page), page)
            for change in [dict(tmdb=0), dict(episode=None), dict(episode=f["episode"] + 1),
                           dict(path="https://example.com/other.jpg")]:
                self.assertFalse(kr_stills.recap_matches(dict(f, **change), page))
            self.assertFalse(kr_stills.recap_matches(f, page + "other/"))

    def test_location_guides_reject_swapped_images_and_source_pages(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        guides = [f for f in frames if "panel" in f
                  and kr_stills.series_guide_matches(f, f["scene_source"])]
        self.assertTrue(guides)
        for f in guides:
            page = f["scene_source"]
            self.assertTrue(kr_stills.reviewed_panel(f, page))
            self.assertFalse(kr_stills.series_guide_matches(dict(f, tmdb=0), page))
            self.assertFalse(kr_stills.series_guide_matches(f, page + "other/"))
            self.assertFalse(kr_stills.reviewed_panel(dict(f, tmdb=0), page))
            self.assertFalse(kr_stills.reviewed_panel(f, page + "other/"))
            wrong = f["path"].replace(".com/", ".com.invalid/", 1)
            self.assertFalse(kr_stills.series_guide_matches(dict(f, path=wrong), page))
        market, forest = [f for f in guides if f["tmdb"] == 79434
                          and "kversal.com/" in f["path"]]
        swapped = dict(market, path=forest["path"])
        self.assertFalse(kr_stills.series_guide_matches(swapped, market["scene_source"]))

    def test_travel_roundup_does_not_authorize_other_photos_or_locations(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        waterfall, pavilion = [next(f for f in frames if f["slug"] == slug and f["tmdb"] == 93541)
                               for slug in ("kr-8ec011f77c6f", "kr-623941ec6929")]
        page = waterfall["scene_source"]
        self.assertEqual(page, pavilion["scene_source"])
        for frame in (waterfall, pavilion):
            self.assertTrue(kr_stills.series_guide_matches(frame, page))
        for key in ("path", "image_sha256", "slug", "source_row"):
            mixed = dict(waterfall, **{key: pavilion[key]})
            self.assertFalse(kr_stills.series_guide_matches(mixed, page), key)

    def test_shared_guide_image_requires_disjoint_panels(self):
        first = dict(path="a", panel=[0, 0, 10, 10], tmdb=123)
        second = dict(first, panel=[10, 0, 10, 10])
        self.assertTrue(kr_stills.separate_panels(first, second))
        for other in [first, dict(second, panel=[9, 0, 10, 10]),
                      dict(second, tmdb=1), dict(second, path="b")]:
            self.assertFalse(kr_stills.separate_panels(first, other))

    def test_guide_panel_must_match_reviewed_source_and_crop(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        panels = [f for f in frames if "panel" in f]
        self.assertEqual({kr_stills.panel_key(f) for f in panels}, set(kr_stills.PANEL_REVIEWS))
        for frame in panels:
            self.assertEqual(kr_stills.location_page(frame), frame["scene_source"])
            self.assertIn("#xywh=pixel:", kr_stills.reference_url(frame))
        first, other = panels[0], panels[-1]
        for change in [dict(panel=[0, 0, 0, 1]), dict(panel=[0, 0, 20000, 1]),
                       dict(panel=[0, 0, 100, 50]), dict(scene_source=other["scene_source"]),
                       dict(path=other["path"]), dict(slug=other["slug"]), dict(panel=None)]:
            with self.assertRaises(ValueError):
                kr_stills.location_page(dict(first, **change))
        without_panel = {k: v for k, v in first.items() if k not in ("panel", "source_size")}
        with self.assertRaises(ValueError):
            kr_stills.location_page(without_panel)

    def test_same_chain_branches_keep_separate_names_and_images(self):
        names = json.loads(kr_stills.FRAME_LIST.with_name("place_names_zh.json").read_text())
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        originals = set()
        for branch, label in [("신중동점", "新中洞店"), ("청라점", "青萝店")]:
            name = "모리셔스 브라운 " + branch
            frame = next(f for f in frames if f["tmdb"] == 128995 and f["location"] == name)
            self.assertEqual(names[name], "Mauritius Brown " + label)
            self.assertNotIn("Brown", frame["zh"])
            originals.add(frame["image_sha256"])
        self.assertEqual(len(originals), 2)

    def test_article_previews_must_match_reviewed_bytes(self):
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        frame = next(f for f in frames if f.get("image_sha256"))
        sample = b"reviewed"
        digest = hashlib.sha256(sample).hexdigest()
        target = [dict(frame, image_sha256=digest)]
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            with self.assertRaisesRegex(ValueError, frame["slug"]):
                kr_stills.verify_article_images(directory, target)
            image = directory / (digest + ".img")
            image.write_bytes(sample)
            kr_stills.verify_article_images(directory, target)
            image.write_bytes(b"changed")
            with self.assertRaisesRegex(ValueError, frame["slug"]):
                kr_stills.verify_article_images(directory, target)

    def test_same_guide_cannot_swap_one_dollar_lawyer_locations(self):
        frames = [f for f in json.loads(kr_stills.FRAME_LIST.read_text())
                  if f["tmdb"] == 201852 and f["slug"] in kr_stills.TRAVEL_SHOTS[201852]]
        self.assertEqual({f["slug"] for f in frames}, set(kr_stills.TRAVEL_SHOTS[201852]))
        for frame in frames:
            self.assertEqual(kr_stills.location_page(frame), frame["scene_source"])
            for other in frames:
                if frame["slug"] == other["slug"]:
                    continue
                with self.assertRaises(ValueError):
                    kr_stills.location_page(dict(frame, path=other["path"],
                                                 image_sha256=other["image_sha256"]))

    def test_location_articles_verify_work_and_do_not_embed_previews_on_public_pages(self):
        catalog = json.loads(seo.STILL_INDEX.read_text())
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        for place, publisher in [
            ("춘천대교", "Travel to Drama"),
            ("씨마크 호텔", "Travel to Drama"),
            ("제일세탁소", "Travel to Drama"),
            ("아르떼뮤지엄 제주", "K Village MODULY"),
            ("목포근대역사관 1관", "Creatrip"),
            ("모리셔스 브라운 신중동점", "Creatrip"),
            ("구룡포공원계단", "Filme-P"),
            ("수원시립한림도서관", "FlyHoneyStars"),
        ]:
            frame = next(f for f in frames if f["location"] == place and "image_sha256" in f)
            page = kr_stills.location_page(frame)
            self.assertEqual(kr_stills.original_url(frame["path"]), frame["path"])
            scene = seo.scene_image(catalog[str(frame["tmdb"])], frame["episode"], frame["slug"])
            html = seo.still_html({"image": scene}, place)
            self.assertIn(publisher, html)
            self.assertIn(page, html)
            self.assertNotIn("<img", html)
            self.assertNotIn(frame["path"], html)
            for change in [dict(tmdb=0), dict(scene_place=""), dict(image_sha256="bad"),
                           dict(scene_source=page + "other/"), dict(path=frame["path"] + "#alias")]:
                with self.assertRaises(ValueError):
                    kr_stills.location_page(dict(frame, **change))


    def test_location_source_requires_the_right_place_and_is_link_only_on_web(self):
        frame = next(f for f in json.loads(kr_stills.FRAME_LIST.read_text())
                     if f["slug"] == "kr-baff09527b53" and f["tmdb"] == 117376)
        row = dict(dramas=dict(tmdb_id=117376), episode_number=18,
                   kr_locations=dict(slug=frame["slug"], name_ko=frame["location"]))
        row["dramas"]["title"] = "빈센조"
        row["scene_description"] = "scene"
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "source.csv"
            path.write_text(f"6591,드라마,빈센조,{frame['location']},식당,scene", encoding="cp949")
            kr_stills.verify_location_rows(path, [row], [frame])
            # A reviewed TMDB episode image can cite a different original episode.
            still = dict(frame, path="/still.jpg", base_episode=18, episode=19, extra=True)
            kr_stills.verify_location_rows(path, [row], [still])
            for change in [dict(base_episode=17), dict(source_row=6592), dict(location="다른 지점")]:
                with self.assertRaises(ValueError):
                    kr_stills.verify_location_rows(path, [row], [dict(still, **change)])
            for change in [dict(source_row=6592), dict(location="다른 지점")]:
                with self.assertRaises(ValueError):
                    kr_stills.verify_location_rows(path, [row], [dict(frame, **change)])
        index = {"117376": {}}
        kr_stills.attach_frames(index, [row], [frame])
        image = seo.scene_image(index["117376"], 18, frame["slug"])
        rendered = seo.still_html(dict(image=image), "文森佐")
        self.assertIn(frame["scene_source"], rendered)
        self.assertNotIn(frame["path"], rendered)
        self.assertNotIn("第 18 集", rendered)
        self.assertIsNone(seo.scene_image(index["117376"], 17, frame["slug"]))
        for change in [dict(scene_source=frame["scene_source"].replace("-20845/", "-20846/")),
                       dict(scene_address=""), dict(source_row=None), dict(location="其他分店"),
                       dict(aliases=["/alias.jpg"])]:
            with self.assertRaises(ValueError):
                kr_stills.attach_frames({"117376": {}}, [row], [dict(frame, **change)])


    def test_coverage_counts_places_once_and_separates_publicity_photos(self):
        scenes = [dict(dramas=dict(tmdb_id=1, title="A"), episode_number=ep,
                       kr_locations=dict(slug=slug, name=slug))
                  for slug, ep in [("a", 2), ("a", 4), ("b", None), ("c", None), ("d", 6)]]
        frames = [dict(tmdb=1, episode=r["episode_number"], slug=r["kr_locations"]["slug"],
                       source="https://example.org", path=f"/{i}.jpg", promotional=i == 2)
                  for i, r in enumerate(scenes[:3])]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "places.csv"
            kr_stills.write_locations(path, scenes, frames)
            with path.open(encoding="utf-8-sig") as f:
                records = list(csv.DictReader(f))
        self.assertEqual([r["匹配状态"] for r in records],
                         ["已匹配", "仅同地点宣传照", "缺集数及画面", "待核对画面"])
        self.assertEqual([r["同机位画面数"] for r in records], ["2", "1", "0", "0"])

    def test_official_guide_does_not_approve_an_unmatched_frame(self):
        row = dict(drama_supplement=False, dramas=dict(tmdb_id=83941, slug="encounter", title="男朋友"),
                   episode_number=None, kr_locations=dict(slug="kr-5492b6040dc6", name="沙川津海滩",
                                                            latitude=37.8, longitude=128.8))
        works, places = seo.organize({"scenes": [row]})
        for page in (seo.render_drama(works["encounter"]), seo.render_location(places["kr-5492b6040dc6"])):
            self.assertIn("www.mof.go.kr", page)
            self.assertNotIn('class="still"', page)
        source = next(g for g in guides.read_guides() if g["tmdb"] == 83941)
        for records in [[source, source], [dict(source, episode=9)],
                        [dict(source, url="https://www.mof.go.kr.example.com/")]]:
            with self.assertRaises(ValueError):
                guides.attach_guides({"83941": {}}, [row], records)

    def test_local_scenes_are_idempotent_and_reuse_the_live_location(self):
        source = guides.read_guides()
        row = dict(dramas=dict(tmdb_id=129888, title="二十五，二十一", slug="2521"),
                   episode_number=2, kr_locations=dict(slug="kr-ca500c4febf3", name="한벽굴",
                                                        name_ko="한벽굴", id="live"))
        rows = guides.add_scenes([row], source)
        self.assertEqual(len(rows), 3)
        self.assertEqual(rows, guides.add_scenes(rows, source))
        self.assertEqual(guides.add_scenes([], source), [])
        self.assertEqual(rows[-1]["kr_locations"]["id"], "live")
        works, places = seo.organize({"scenes": rows})
        self.assertEqual(len(places), 2)
        self.assertEqual(seo.place_count(works["2521"]), 2)
        html = seo.render_drama(works["2521"])
        self.assertEqual(html.count('class="still"'), 3)
        self.assertIn("寒碧隧道", html)
        self.assertIn("chinese.visitkorea.or.kr", html)
        self.assertIn("tour.jeonju.go.kr", html)

    def test_episode_recovery_preserves_pinned_and_explicit_scenes(self):
        row = dict(dramas=dict(tmdb_id=1), episode_number=None, scene_description="6화에서",
                   kr_locations=dict(slug="forest"))
        self.assertEqual(guides.recover_episodes([row], set())[0]["episode_number"], 6)
        self.assertIsNone(guides.recover_episodes([row], {(1, None, "forest")})[0]["episode_number"])
        self.assertEqual(guides.recover_episodes([row, row], set()), [row, row])
        explicit = dict(row, episode_number=4)
        self.assertEqual(guides.recover_episodes([explicit], set()), [explicit])
        extra = dict(tmdb=1, base_episode=4, episode=6, extra=True, slug="forest")
        self.assertEqual(len(guides.add_scenes([explicit], [extra])), 2)
        with self.assertRaises(ValueError):
            guides.add_scenes([explicit], [dict(extra, episode=8)])

    def test_reviewed_range_start_preserves_undated_scene(self):
        row = dict(dramas=dict(tmdb_id=1), episode_number=None, scene_description="2~4화에서",
                   kr_locations=dict(slug="bridge"))
        extra = dict(tmdb=1, base_episode=None, episode=2, extra=True, slug="bridge")
        result = guides.add_scenes([row], [extra])
        self.assertEqual([r["episode_number"] for r in result], [None, 2])
        with self.assertRaises(ValueError):
            guides.add_scenes([row], [dict(extra, episode=3)])
        with self.assertRaises(ValueError):
            guides.add_scenes([dict(row, scene_description="12~14화에서")], [extra])

    def test_explore_catalog_only_opens_reviewed_scenes(self):
        index = json.loads(seo.STILL_INDEX.read_text())
        data = json.loads(seo.STILL_INDEX.with_name("kr_explore.json").read_text())
        self.assertEqual(set(data["works"]), set(index))
        self.assertTrue(all(w["count"] > 0 and w["name"] for w in data["works"].values()))
        keys = {(r["dramas"]["tmdb_id"], r["episode_number"], r["kr_locations"]["slug"])
                for r in data["reviewed"] if r["kr_locations"].get("id")}
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        self.assertEqual(keys, {(f["tmdb"], f["episode"], f["slug"]) for f in frames})
        self.assertEqual(len(keys), len(data["reviewed"]))

    def test_explore_counts_one_location_across_episodes(self):
        rows = [{"dramas": dict(tmdb_id=1, title="A", slug="a"),
                 "kr_locations": dict(id="bridge", slug="test"), "episode_number": ep}
                for ep in [1, 2]]
        data = kr_stills.explore_catalog(rows, {"1": {"frames": {"2:test": {}}}})
        self.assertEqual(data["works"]["1"]["count"], 1)
        self.assertEqual([r["episode_number"] for r in data["reviewed"]], [2])

    def test_bundle_has_series_images_without_posters(self):
        catalog = json.loads(seo.STILL_INDEX.read_text())
        self.assertTrue(catalog)
        for tid, entry in catalog.items():
            self.assertTrue(entry["stills"], tid)
            for path in entry["stills"] + list(entry["episodes"].values()):
                self.assertTrue(kr_stills.valid(path) or path.startswith((
                    "https://static.tvmaze.com/", "https://i.ytimg.com/vi/"
                )), path)

    def test_episode_gallery_batches_deduplicates_and_retries_missing_resources(self):
        def fetch(base, key, tid, append):
            paths = append.split(",")
            self.assertLessEqual(len(paths), 20)
            return {path: {"stills": [{"file_path": f} for f in
                                     ("/a.jpg", "bad", "/a.jpg", *kr_stills.TITLE_CARDS)]}
                    for path in paths if path != "season/1/episode/2/images"}

        with tempfile.TemporaryDirectory() as tmp, patch.object(
                kr_stills, "fetch_details", side_effect=fetch) as lookup:
            numbers = {str(n) for n in range(1, 23)}
            gallery = kr_stills.episode_gallery("", "", 1, numbers, Path(tmp), True)
            self.assertEqual(gallery, {n: ["/a.jpg"] for n in numbers - {"2"}})
            self.assertEqual(lookup.call_count, 2)
            lookup.reset_mock()
            kr_stills.episode_gallery("", "", 1, numbers, Path(tmp), True)
            lookup.assert_called_once_with("", "", 1, "season/1/episode/2/images")

    def test_episode_gallery_requires_review_and_exact_episode(self):
        for ep in (None, 1, 2):
            index = {"1": {"episodes": {}, "stills": [], "episodeStills": {"2": ["/a.jpg", "/b.jpg"]}}}
            frame = dict(tmdb=1, episode=ep, slug="p", path="/a.jpg", zh="构图", en="Hint",
                         aliases=["/b.jpg"])
            row = dict(dramas=dict(tmdb_id=1), episode_number=ep, kr_locations=dict(slug="p"))
            self.assertIsNone(seo.scene_image(index["1"], ep, "p"))
            if ep == 2:
                kr_stills.attach_frames(index, [row], [frame])
                self.assertEqual(seo.scene_image(index["1"], ep, "p")[0], "/a.jpg")
            else:
                with self.assertRaises(ValueError):
                    kr_stills.attach_frames(index, [row], [frame])

    def test_reviewed_backdrops_beyond_limit_must_still_exist(self):
        paths = [f"/{n}.jpg" for n in range(16)]
        entry = kr_stills.extract({"images": {"backdrops": [{"file_path": p} for p in paths]}},
                                  {paths[14], "/removed.jpg"})
        self.assertEqual(entry["stills"], paths[:12] + [paths[14]])

    def test_extraction_and_episode_fallback(self):
        entry = kr_stills.extract({
            "images": {"backdrops": [{"file_path": "/b.jpg", "iso_639_1": "ko"},
                                     {"file_path": "/a.jpg"}, {"file_path": "bad"}]},
            "backdrop_path": "/a.jpg",
            "season/1": {"episodes": [{"episode_number": 2, "still_path": "/two.jpg"},
                                       {"episode_number": 3, "still_path": None}]},
        })
        self.assertEqual(entry["stills"], ["/a.jpg", "/b.jpg"])
        self.assertIsNone(seo.scene_image(entry, 2, "abc"))
        self.assertIsNone(seo.scene_image(entry, 3, "abc"))
        self.assertIsNone(seo.scene_image(entry, None, "abd"))
        self.assertIsNone(seo.scene_image({"poster": "/p.jpg"}, 3, "a"))

    def test_catalog_matches_review_list_exactly(self):
        catalog = json.loads(seo.STILL_INDEX.read_text())
        frames = json.loads(kr_stills.FRAME_LIST.read_text())
        scenes = [
            {"dramas": {"tmdb_id": f["tmdb"]}, "episode_number": f["episode"],
             "kr_locations": {"slug": f["slug"], "name_ko": f.get("location")}} for f in frames
        ]
        rebuilt = {k: {i: v for i, v in e.items() if i != "frames"} for k, e in catalog.items()}
        kr_stills.attach_frames(rebuilt, scenes, frames)
        self.assertEqual(rebuilt, catalog)
        self.assertTrue(frames)
        for f in frames:
            self.assertTrue(f["source"].startswith("https://"))
            entry = catalog[str(f["tmdb"])]
            self.assertEqual(seo.scene_image(entry, f["episode"], f["slug"])[0], kr_stills.reference_url(f))
            self.assertIsNone(seo.scene_image(entry, f["episode"], "unreviewed"))

    def test_conflicts_or_changed_artwork_block_refresh(self):
        frame = dict(tmdb=1, episode=2, slug="a", path="/frame.jpg", zh="提示", en="hint")
        scenes = [{"dramas": {"tmdb_id": 1}, "episode_number": 2, "kr_locations": {"slug": slug}}
                  for slug in ["a", "b"]]
        for frames in [[frame, frame], [frame, dict(frame, slug="b")],
                       [dict(frame, slug="missing")], [dict(frame, path="/other.jpg")]]:
            with self.assertRaises(ValueError):
                kr_stills.attach_frames({"1": {"episodes": {"2": "/frame.jpg"}, "stills": []}}, scenes, frames)

    def test_alias_must_belong_to_work_and_cannot_be_another_frame(self):
        frame = dict(tmdb=1, episode=2, slug="a", path="/a.jpg", zh="构图", en="Hint",
                     aliases=["/b.jpg"])
        scenes = [{"dramas": {"tmdb_id": 1}, "episode_number": 2, "kr_locations": {"slug": slug}}
                  for slug in ["a", "b"]]
        for frames in [[frame, dict(frame, slug="b", path="/b.jpg", aliases=[])],
                       [dict(frame, aliases=["/missing.jpg"])],
                       [dict(frame, aliases=["/a.jpg"])]]:
            with self.assertRaises(ValueError):
                kr_stills.attach_frames({"1": {"episodes": {"2": "/b.jpg"}, "stills": ["/a.jpg"]}},
                                        scenes, frames)

    def test_title_and_location_share_only_the_reviewed_image(self):
        data = {"scenes": [{
            "episode_number": 14,
            "dramas": {"tmdb_id": 99654, "slug": "18-again", "title": "再次十八岁"},
            "kr_locations": {"name": "A", "slug": slug, "latitude": 37.5, "longitude": 127},
        } for slug in ["kr-1837283eab49", "other"]]}
        dramas, places = seo.organize(data)
        for page in [seo.render_drama(dramas["18-again"]), seo.render_location(places["kr-1837283eab49"])]:
            self.assertEqual(page.count('class="still"'), 1)
            self.assertIn("第 14 集画面", page)
            self.assertIn("TMDB", page)
            self.assertNotIn("不一定是这个地点", page)
        self.assertNotIn('class="still"', seo.render_location(places["other"]))


if __name__ == "__main__":
    unittest.main()
