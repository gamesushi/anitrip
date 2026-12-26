#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kr_collect 的测试。数据是编的测试数据。
运行：python3 -m unittest tools/test_kr_collect.py
"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import kr_collect as c  # noqa: E402

DRAMA = {"title": "테스트극", "tmdb_id": 99999, "slug": "test-drama"}
SRC_GOV = {"url": "https://www.tour.go.kr/x", "name": "관광", "evidence": "촬영지"}
SRC_BLOG = {"url": "https://blog.naver.com/abc/1"}
SRC_NEWS = {"url": "https://www.chosun.com/a"}


def cand(**kw):
    base = {
        "place_name": "테스트 장소",
        "address": "서울특별시 중구 세종대로 99",
        "lat": 37.5662,
        "lng": 126.9752,
        "episode": 1,
        "sources": [SRC_GOV],
    }
    base.update(kw)
    return base


class KeywordTests(unittest.TestCase):
    def test_three_languages(self):
        words = c.keywords("도깨비", "Goblin", "鬼怪")
        self.assertIn("도깨비 촬영지", words)
        self.assertIn("Goblin filming locations", words)
        self.assertIn("鬼怪 取景地", words)

    def test_skips_empty_language(self):
        self.assertTrue(all("Goblin" not in w for w in c.keywords("도깨비")))


class ScoreTests(unittest.TestCase):
    def test_domains(self):
        self.assertEqual(c.score_source("https://www.tour.go.kr/a"), ("government", 0.95))
        self.assertEqual(c.score_source("https://korean.visitkorea.or.kr/a")[0], "tourism_agency")
        self.assertEqual(c.score_source("https://blog.naver.com/x/1"), ("blog", 0.3))
        self.assertEqual(c.score_source("https://random.example.com")[0], "other")

    def test_confidence(self):
        self.assertEqual(c.confidence([], None), 0.0)
        self.assertEqual(c.confidence([0.3], None), 0.3)
        # 多一个来源加分，上限 0.99
        self.assertGreater(c.confidence([0.6, 0.3], None), 0.6)
        self.assertLessEqual(c.confidence([0.95, 0.95, 0.95, 0.95, 0.95], True), 0.99)
        # 坐标对不上要扣分
        self.assertLess(c.confidence([0.95], False), 0.7)


class ProcessTests(unittest.TestCase):
    def run_build(self, candidates, existing=None, geocoder=None):
        return c.process({"drama": DRAMA, "candidates": candidates}, existing, geocoder)

    def test_rejects_without_source_or_name_or_coords_or_outside_korea(self):
        acc, rej, s = self.run_build([
            cand(sources=[]),
            cand(place_name=""),
            cand(lat=None, lng=None),
            cand(lat=46.8, lng=-71.2, place_name="캐나다"),
            cand(place_name="정상"),
        ])
        self.assertEqual(s["accepted"], 1)
        self.assertEqual(len(rej), 4)
        self.assertIn("没有来源", rej[0]["reason"])

    def test_geocoder_fills_missing_coordinates(self):
        acc, rej, _ = self.run_build(
            [cand(lat=None, lng=None)], geocoder=lambda a: (37.5, 126.9)
        )
        self.assertEqual((acc[0]["lat"], acc[0]["lng"]), (37.5, 126.9))
        self.assertIn("NAVER", acc[0]["geocode_note"])

    def test_geocoder_mismatch_lowers_confidence(self):
        near, _, _ = self.run_build([cand()], geocoder=lambda a: (37.5662, 126.9752))
        far, _, _ = self.run_build([cand()], geocoder=lambda a: (35.1, 129.0))
        self.assertGreater(near[0]["confidence"], far[0]["confidence"])
        self.assertIn("相差", far[0]["geocode_note"])

    def test_geocoder_error_does_not_crash(self):
        def boom(_):
            raise RuntimeError("quota")
        acc, _, _ = self.run_build([cand(lat=None, lng=None)], geocoder=boom)
        self.assertEqual(acc, [])  # 没坐标，被拒绝

    def test_same_place_twice_merges_sources_and_keeps_both_scenes(self):
        acc, _, _ = self.run_build([
            cand(sources=[SRC_BLOG], episode=1),
            cand(sources=[SRC_NEWS], episode=5),
        ])
        self.assertEqual(len(acc), 1)
        self.assertEqual(len(acc[0]["sources"]), 2)
        self.assertEqual(len(acc[0]["extra_scenes"]), 1)

    def test_duplicate_rules(self):
        existing = [{
            "slug": "kr-old", "name_ko": "테스트 장소",
            "address_ko": "서울특별시 중구 세종대로 99",
            "latitude": 37.5662, "longitude": 126.9752, "external_ids": {},
        }]
        # 名字相近 + 距离很近 → 同一个地点
        acc, _, s = self.run_build([cand()], existing)
        self.assertEqual(acc[0]["duplicate"], {"kind": "same", "slug": "kr-old"})
        self.assertEqual(acc[0]["slug"], "kr-old")

        # 只有名字一样，离得远 → 不合并，也不提示
        acc, _, _ = self.run_build([cand(lat=35.1, lng=129.0, address="부산")], existing)
        self.assertIsNone(acc[0]["duplicate"])

        # 名字不同，但在 15 米内 → 疑似，交给人
        acc, _, _ = self.run_build([cand(place_name="완전 다른 이름", address="")], existing)
        self.assertEqual(acc[0]["duplicate"]["kind"], "maybe")

        # 外部 ID 相同 → 同一个
        ex2 = [{**existing[0], "external_ids": {"naver": "7"}, "latitude": 35.0, "longitude": 129.0}]
        acc, _, _ = self.run_build([cand(external_ids={"naver": "7"})], ex2)
        self.assertEqual(acc[0]["duplicate"]["kind"], "same")

    def test_name_alone_never_merges(self):
        existing = [{"slug": "kr-far", "name_ko": "테스트 장소", "address_ko": "",
                     "latitude": 36.0, "longitude": 128.0, "external_ids": {}}]
        self.assertIsNone(c.classify_duplicate(
            {"place_name": "테스트 장소", "address": "", "lat": 37.5, "lng": 126.9, "external_ids": {}},
            existing[0]))


class SqlTests(unittest.TestCase):
    def build(self, candidates, existing=None):
        acc, rej, s = c.process({"drama": DRAMA, "candidates": candidates}, existing)
        return acc, c.to_sql(DRAMA, acc)

    def test_everything_is_pending_and_marked_ai(self):
        _, text = self.build([cand(), cand(place_name="두번째", lat=37.8, lng=128.8, address="강원도 강릉시")])
        self.assertNotIn("'verified'", text)
        self.assertIn("'pending'", text)
        self.assertIn("'ai'", text)
        self.assertEqual(text.count("insert into public.kr_locations"), 2)
        self.assertIn("source_type", text)
        self.assertTrue(text.strip().endswith("commit;"))

    def test_same_as_existing_reuses_location_row(self):
        existing = [{"slug": "kr-old", "name_ko": "테스트 장소",
                     "address_ko": "서울특별시 중구 세종대로 99",
                     "latitude": 37.5662, "longitude": 126.9752, "external_ids": {}}]
        _, text = self.build([cand()], existing)
        self.assertNotIn("insert into public.kr_locations", text)
        self.assertIn("'kr-old'", text)

    def test_quotes_are_escaped(self):
        _, text = self.build([cand(scene_description="it's here")])
        self.assertIn("it''s here", text)

    def test_unknown_source_type_falls_back_to_other(self):
        _, text = self.build([cand(sources=[{"url": "https://x.example/a", "type": "weird"}])])
        self.assertIn("'other'", text)

    def test_cli_writes_files(self):
        d = tempfile.mkdtemp()
        path = os.path.join(d, "c.json")
        with open(path, "w", encoding="utf-8") as f:
            json.dump({"drama": DRAMA, "candidates": [cand()]}, f)
        out = os.path.join(d, "out")
        c.main(["build", "--candidates", path, "--out-dir", out])
        self.assertTrue(os.path.exists(os.path.join(out, "import.sql")))
        review = open(os.path.join(out, "review.md"), encoding="utf-8").read()
        self.assertIn("테스트 장소", review)
        self.assertIn("置信度", review)


if __name__ == "__main__":
    unittest.main()
