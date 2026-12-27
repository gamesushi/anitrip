#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kr_gov_bulk / kr_tmdb_match 的测试（编的数据）。
运行：python3 -m unittest tools/test_kr_gov_bulk.py
"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import kr_gov_bulk as b  # noqa: E402
import kr_gov_import as g  # noqa: E402
import kr_tmdb_match as t  # noqa: E402


def item(title, place, lat, lng, address="서울특별시 중구 세종대로 99", desc="", ptype="cafe", no="1"):
    return {
        "id": no, "media_type": "drama", "title": title, "place_name": place, "place_type": ptype,
        "description": desc, "opening_hours": "", "break_time": "", "closed_days": "",
        "address": address, "latitude": lat, "longitude": lng, "phone": "", "last_written": "2022-11-25",
    }


ITEMS = [
    item("A극", "카페1", 37.5, 126.9, desc="3회에서 등장", no="1"),
    item("A극", "카페1", 37.5, 126.9, desc="같은 곳 또 나옴", no="2"),       # 同剧同地点：只留一个场景
    item("B극", "카페1", 37.5, 126.9, no="3"),                                 # 另一部剧的同一地点
    item("B극", "황해", 37.5, 126.4, no="4"),                                  # 坐标落在海里
    item("B극", "어딘가", 37.6, 127.0, address="알 수 없는 주소", no="5"),     # 认不出行政区
    item("C극", "다른곳", 37.5, 126.9, no="6"),                                # 没匹配上
    item("D극", "동명", 37.5, 126.9, no="7"),                                  # 有多个同名
]
MATCHES = [
    {"title": "A극", "tmdb": 1, "slug": "tmdb-1", "rows": 2},
    {"title": "B극", "tmdb": 2, "slug": "tmdb-2", "rows": 3},
    {"title": "C극", "tmdb": None, "rows": 1},
    {"title": "D극", "tmdb": 4, "slug": "tmdb-4", "rows": 1, "ambiguous": True},
]


class BulkTests(unittest.TestCase):
    def setUp(self):
        self.sections, self.verify, self.report = b.build(ITEMS, MATCHES)
        self.text = "\n".join(self.sections)

    def test_counts_and_skips(self):
        self.assertEqual(self.report["dramas"], 2)
        self.assertEqual(self.report["locations"], 3)   # 카페1 / 황해 / 어딘가
        self.assertEqual(self.report["scenes"], 4)      # A-카페1, B-카페1, B-황해, B-어딘가
        self.assertEqual(self.report["skipped_rows_by_reason"], {"没匹配到 TMDB，跳过": 1, "有多个同名，跳过": 1})

    def test_coordinate_check(self):
        self.assertEqual(self.report["coordinate_check"], {"ok": 1, "bad": 1, "unknown": 1})
        self.assertEqual(self.report["bad_coordinates"][0]["place"], "황해")

    def test_nothing_is_published_by_import(self):
        self.assertNotIn("'verified'", self.text)
        self.assertIn("'pending'", self.text)
        self.assertIn("'gov_data'", self.text)

    def test_every_statement_is_repeatable(self):
        for s in self.sections:
            self.assertTrue("on conflict" in s or "not exists" in s, s[:80])

    def test_episode_is_integer_cast(self):
        self.assertIn("v.ep::int", self.text)
        self.assertIn(", 3, '카페1'", self.text)

    def test_verify_skips_unknown_and_flags_bad(self):
        self.assertIn("needs_update", self.verify)
        bad_slug = self.report["bad_coordinates"][0]["slug"]
        self.assertIn(bad_slug, self.verify)
        unknown_slug = g.location_slug("어딘가", 37.6, 127.0)
        self.assertIn(unknown_slug, self.verify)
        # 认不出地区的不会被改成 verified：两处 not in 列表里都有它
        self.assertEqual(self.verify.count(unknown_slug), 2)
        self.assertIn("begin;", self.verify)
        self.assertIn("commit;", self.verify)

    def test_chunks_respect_size(self):
        import tempfile
        old = b.CHUNK_BYTES
        b.CHUNK_BYTES = 800
        try:
            d = tempfile.mkdtemp()
            files = b.write_chunks(self.sections, d)
        finally:
            b.CHUNK_BYTES = old
        self.assertGreater(len(files), 1)
        order = "".join(open(f, encoding="utf-8").read() for f in files)
        self.assertLess(order.index("insert into public.dramas"), order.index("insert into public.kr_locations"))
        self.assertLess(order.index("insert into public.kr_locations"), order.index("insert into public.drama_scenes"))


class MatchTests(unittest.TestCase):
    def test_norm_ignores_spaces_and_punctuation(self):
        self.assertEqual(t.norm("(아는 건 별로 없지만) 가족입니다"), t.norm("아는 건 별로 없지만 가족입니다"))
        self.assertNotEqual(t.norm("펜트하우스 3"), t.norm("펜트하우스"))

    def test_only_korean_exact_original_name(self):
        results = [
            {"id": 1, "original_name": "시그널", "original_language": "ko"},
            {"id": 2, "original_name": "시그널", "original_language": "ja"},
            {"id": 3, "original_name": "시그널 2", "original_language": "ko"},
        ]
        self.assertEqual([r["id"] for r in t.match("시그널", results)], [1])


if __name__ == "__main__":
    unittest.main()
