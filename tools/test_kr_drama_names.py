#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kr_drama_names 的测试。运行：python3 -m unittest tools/test_kr_drama_names.py"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import kr_drama_names as n  # noqa: E402


class NameTests(unittest.TestCase):
    def test_kebab(self):
        self.assertEqual(n.kebab("Crash Landing on You"), "crash-landing-on-you")
        self.assertEqual(n.kebab("It's Okay, That's Love!"), "it-s-okay-that-s-love")
        self.assertEqual(n.kebab("사랑"), "")
        self.assertEqual(n.kebab(None), "")

    def test_slug_collision_uses_year_then_gives_up(self):
        taken = {"signal"}
        names = [
            {"tmdb": 1, "en": "Signal", "year": "2016"},
            {"tmdb": 2, "en": "Signal", "year": "2016"},      # 第二个也撞：年份写法已被占
            {"tmdb": 3, "en": "", "year": "2020"},            # 没有英文名
        ]
        slugs = n.assign_slugs(names, taken)
        self.assertEqual(slugs, {1: "signal-2016"})
        self.assertNotIn(2, slugs)
        self.assertNotIn(3, slugs)

    def test_sql_only_renames_tmdb_slugs_and_keeps_existing_chinese(self):
        names = [
            {"tmdb": 5, "zh": "中文名", "original": "한글", "en": "X", "year": "2020"},
            {"tmdb": 6, "zh": "", "original": "한글", "en": "Y", "year": "2020"},
        ]
        sql = n.build_sql(names, {5: "x", 6: "y"})
        self.assertIn("d.slug like 'tmdb-%'", sql)
        self.assertIn("coalesce(v.zh, d.translated_title)", sql)
        self.assertIn("(5, '中文名'::text, 'x'::text)", sql)
        self.assertIn("(6, null::text, 'y'::text)", sql)
        self.assertIn("begin;", sql)
        self.assertIn("commit;", sql)

    def test_quotes_are_escaped(self):
        sql = n.build_sql([{"tmdb": 7, "zh": "它's", "original": "", "en": "", "year": ""}], {})
        self.assertIn("它''s", sql)


if __name__ == "__main__":
    unittest.main()
