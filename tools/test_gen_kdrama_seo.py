#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""gen_kdrama_seo 的测试（编的测试数据）。
运行：python3 -m unittest tools/test_gen_kdrama_seo.py
"""
import json
import os
import re
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET

sys.path.insert(0, os.path.dirname(__file__))
import gen_kdrama_seo as s  # noqa: E402


def loc(slug, name, lat=37.5, lng=126.9):
    return {
        "slug": slug, "name": name, "name_ko": name + "-ko", "name_en": "",
        "address_ko": "서울특별시 중구", "latitude": lat, "longitude": lng,
        "region": "서울특별시", "city": "중구", "category": "street",
    }


def drama(slug, title, overview="简介"):
    return {
        "tmdb_id": 1, "slug": slug, "title": title, "original_title": title + "-ko",
        "translated_title": "", "overview": overview, "poster_path": "/p.jpg",
        "first_air_date": "2016-12-02",
    }


DATA = {
    "scenes": [
        {"episode_number": 1, "scene_title": "", "scene_description": "第一场",
         "kr_locations": loc("place-a", "地点A"), "dramas": drama("goblin", "鬼怪", "<script>alert(1)</script>")},
        # 同一个地点出现在第二部剧里
        {"episode_number": 3, "scene_title": "", "scene_description": "",
         "kr_locations": loc("place-a", "地点A"), "dramas": drama("other", "另一部")},
        {"episode_number": None, "scene_title": "", "scene_description": "",
         "kr_locations": loc("place-b", "地点B", 37.9, 128.8), "dramas": drama("goblin", "鬼怪", "<script>alert(1)</script>")},
        # 坏数据：没有地点
        {"episode_number": 2, "kr_locations": None, "dramas": drama("goblin", "鬼怪")},
    ],
    "media": [
        {"image_url": "https://img.example/a.jpg", "source_name": "观光公社", "source_url": "https://x",
         "copyright_owner": "KTO", "license_type": "CC BY", "attribution": "© KTO",
         "kr_locations": {"slug": "place-a"}},
        # 没有许可信息：不能用
        {"image_url": "https://img.example/b.jpg", "source_name": "x", "license_type": "",
         "kr_locations": {"slug": "place-b"}},
    ],
}


class SeoTests(unittest.TestCase):
    def setUp(self):
        self.out = tempfile.mkdtemp()
        self.counts = s.generate(DATA, self.out, today="2026-12-27")

    def read(self, *parts):
        with open(os.path.join(self.out, *parts), encoding="utf-8") as f:
            return f.read()

    def test_counts_and_files(self):
        self.assertEqual(self.counts, (2, 2))
        for path in [
            ("k-drama", "index.html"),
            ("k-drama", "title", "goblin", "index.html"),
            ("k-drama", "title", "other", "index.html"),
            ("k-drama", "location", "place-a", "index.html"),
            ("k-drama", "location", "place-b", "index.html"),
            ("sitemap.xml",), ("robots.txt",),
        ]:
            self.assertTrue(os.path.exists(os.path.join(self.out, *path)), path)

    def test_every_json_ld_block_parses(self):
        for root, _, files in os.walk(self.out):
            for name in files:
                if not name.endswith(".html"):
                    continue
                text = open(os.path.join(root, name), encoding="utf-8").read()
                blocks = re.findall(r'<script type="application/ld\+json">\n(.*?)\n</script>', text, re.S)
                self.assertEqual(len(blocks), 1, name)
                data = json.loads(blocks[0])
                self.assertEqual(data["@context"], "https://schema.org")

    def test_drama_page_has_series_list_and_breadcrumb(self):
        text = self.read("k-drama", "title", "goblin", "index.html")
        ld = json.loads(re.search(r'ld\+json">\n(.*?)\n</script>', text, re.S).group(1))
        types = [n["@type"] for n in ld["@graph"]]
        self.assertEqual(types, ["TVSeries", "ItemList", "BreadcrumbList"])
        self.assertEqual(ld["@graph"][1]["numberOfItems"], 2)
        self.assertIn('rel="canonical" href="https://anitrip.pages.dev/k-drama/title/goblin/"', text)
        self.assertIn("image.tmdb.org/t/p/w500/p.jpg", text)
        self.assertIn("未经 TMDB 认可或认证", text)

    def test_location_page_geo_and_shared_dramas(self):
        text = self.read("k-drama", "location", "place-a", "index.html")
        ld = json.loads(re.search(r'ld\+json">\n(.*?)\n</script>', text, re.S).group(1))
        place = ld["@graph"][0]
        self.assertEqual(place["@type"], "TouristAttraction")
        self.assertEqual(place["geo"]["latitude"], 37.5)
        self.assertEqual(len(place["subjectOf"]), 2)
        self.assertIn("map.naver.com", text)
        self.assertIn("map.kakao.com", text)

    def test_image_needs_license_and_shows_credit(self):
        a = self.read("k-drama", "location", "place-a", "index.html")
        b = self.read("k-drama", "location", "place-b", "index.html")
        self.assertIn("https://img.example/a.jpg", a)
        self.assertIn("CC BY", a)
        self.assertIn("© KTO", a)
        self.assertNotIn("img.example/b.jpg", b)

    def test_user_text_is_escaped(self):
        text = self.read("k-drama", "title", "goblin", "index.html")
        self.assertNotIn("<script>alert(1)</script>", text)
        self.assertIn("&lt;script&gt;", text)
        # JSON-LD 里也不能出现裸的 </script>
        for block in re.findall(r'ld\+json">\n(.*?)\n</script>', text, re.S):
            self.assertNotIn("<", block)

    def test_sitemap(self):
        root = ET.fromstring(self.read("sitemap.xml").encode("utf-8"))
        ns = {"s": "http://www.sitemaps.org/schemas/sitemap/0.9"}
        locs = [e.text for e in root.findall("s:url/s:loc", ns)]
        self.assertIn("https://anitrip.pages.dev/", locs)
        self.assertIn("https://anitrip.pages.dev/k-drama/", locs)
        self.assertIn("https://anitrip.pages.dev/k-drama/title/goblin/", locs)
        self.assertIn("https://anitrip.pages.dev/k-drama/location/place-b/", locs)
        self.assertEqual(len(locs), len(set(locs)))

    def test_robots_points_at_sitemap(self):
        self.assertIn("Sitemap: https://anitrip.pages.dev/sitemap.xml", self.read("robots.txt"))

    def test_empty_data_still_writes_index_robots_sitemap(self):
        out = tempfile.mkdtemp()
        self.assertEqual(s.generate({"scenes": [], "media": []}, out), (0, 0))
        self.assertTrue(os.path.exists(os.path.join(out, "k-drama", "index.html")))
        self.assertTrue(os.path.exists(os.path.join(out, "robots.txt")))

    def test_fetch_rest_pages_until_short_page(self):
        import io
        import urllib.request

        calls = []

        class Resp(io.BytesIO):
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

        def fake_urlopen(req, timeout=0):
            calls.append(req.full_url)
            offset = int(req.full_url.split("offset=")[1].split("&")[0])
            n = s.PAGE if offset == 0 else 3
            return Resp(json.dumps([{"i": offset + i} for i in range(n)]).encode())

        original = urllib.request.urlopen
        urllib.request.urlopen = fake_urlopen
        try:
            rows = s.fetch_rest("https://x.supabase.co", "k", "drama_scenes", {"order": "id.asc"})
        finally:
            urllib.request.urlopen = original
        self.assertEqual(len(rows), s.PAGE + 3)
        self.assertEqual(len(calls), 2)
        self.assertIn("limit=1000", calls[0])
        self.assertIn("order=id.asc", calls[0])

    def test_scenes_are_sorted_by_episode_on_the_page(self):
        data = {"scenes": [
            {"episode_number": None, "scene_description": "", "kr_locations": loc("l3", "地点C"), "dramas": drama("x", "剧")},
            {"episode_number": 5, "scene_description": "", "kr_locations": loc("l2", "地点B"), "dramas": drama("x", "剧")},
            {"episode_number": 2, "scene_description": "", "kr_locations": loc("l1", "地点A"), "dramas": drama("x", "剧")},
        ]}
        dramas, _ = s.organize(data)
        self.assertEqual([sp["loc"]["name"] for sp in dramas["x"]["spots"]], ["地点A", "地点B", "地点C"])

    def test_cli_with_fixture(self):
        d = tempfile.mkdtemp()
        fixture = os.path.join(d, "f.json")
        with open(fixture, "w", encoding="utf-8") as f:
            json.dump(DATA, f)
        s.main(["--fixture", fixture, "--out", os.path.join(d, "o")])
        self.assertTrue(os.path.exists(os.path.join(d, "o", "sitemap.xml")))


if __name__ == "__main__":
    unittest.main()
