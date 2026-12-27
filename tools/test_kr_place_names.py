#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kr_place_names 的测试。运行：python3 -m unittest tools/test_kr_place_names.py"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import kr_place_names as p  # noqa: E402


class PlaceNameTests(unittest.TestCase):
    def test_only_fully_chinese_translations_are_used(self):
        self.assertTrue(p.usable("남이섬", "南怡岛"))
        self.assertTrue(p.usable("63스퀘어", "63大厦"))
        self.assertTrue(p.usable("우드스탁", "Woodstock"))      # 拉丁字母也算没有韩文
        self.assertFalse(p.usable("장한평역", "장한평站"))        # 中韩混合
        self.assertFalse(p.usable("무궁화로", "무궁화로"))        # 原样
        self.assertFalse(p.usable("남이섬", ""))                  # 空
        self.assertFalse(p.usable("Cafe", "咖啡"))                # 原名没有韩文，不动
        self.assertFalse(p.usable("남이섬", "南怡岛\n" + "x"))    # 含换行
        self.assertFalse(p.usable("a가", "很长" * 30))            # 长得离谱

    def test_pick(self):
        got = p.pick({"남이섬": "南怡岛", "장한평역": "장한평站", "무궁화로": "무궁화로"})
        self.assertEqual(got, {"남이섬": "南怡岛"})

    def test_sql_only_touches_untranslated_names_and_keeps_korean_for_navigation(self):
        sql = p.build_sql({"남이섬": "南怡岛", "it's": "它's"})
        self.assertIn("l.name_ko = v.ko and l.name = l.name_ko", sql)
        self.assertIn("set name = v.zh", sql)
        self.assertNotIn("name_ko = v.zh", sql)
        self.assertIn("它''s", sql)
        self.assertTrue(sql.strip().endswith("commit;"))

    def test_sql_is_chunked(self):
        mapping = {f"이름{i}": f"名{i}" for i in range(1000)}
        sql = p.build_sql(mapping, chunk=400)
        self.assertEqual(sql.count("update public.kr_locations"), 3)

    def test_merge_dir_requires_every_name(self):
        d = tempfile.mkdtemp()
        with open(os.path.join(d, "in_1.json"), "w", encoding="utf-8") as f:
            json.dump(["가", "나"], f)
        with open(os.path.join(d, "out_1.json"), "w", encoding="utf-8") as f:
            json.dump({"가": "甲"}, f)
        with self.assertRaises(SystemExit):
            p.merge_dir(d)
        with open(os.path.join(d, "out_1.json"), "w", encoding="utf-8") as f:
            json.dump({"가": "甲", "나": "乙"}, f)
        self.assertEqual(p.merge_dir(d), {"가": "甲", "나": "乙"})


if __name__ == "__main__":
    unittest.main()
