#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""kr_gov_import 的测试。数据是编的测试数据（不是政府数据），只检查脚本逻辑。
运行：python3 -m unittest tools/test_kr_gov_import.py
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(__file__))
import kr_gov_import as g  # noqa: E402

HEADER = "연번,미디어타입,제목,장소명,장소타입,장소설명,영업시간,브레이크타임,휴무일,주소,위도,경도,전화번호,최종작성일\n"
ROWS = [
    # 正常的剧行
    "1,드라마,테스트극,테스트 카페,카페,설명 'A',10:00~20:00,,월,서울특별시 중구 세종대로 99,37.5,126.9,02-000,2022-11-25",
    # 同一个地点出现在第二行（同剧）：场景要去重
    "2,드라마,테스트극,테스트 카페,카페,,,,,서울특별시 중구 세종대로 99,37.5,126.9,,2022-11-25",
    # 电影：跳过
    "3,영화,영화제목,영화 장소,기타,,,,,부산 해운대구,35.1,129.1,,2022-11-25",
    # 坐标在国外：跳过
    "4,드라마,테스트극,캐나다 거리,거리,,,,,퀘벡,46.8,-71.2,,2022-11-25",
    # 没有坐标：跳过
    "5,드라마,테스트극,좌표없음,기타,,,,,강릉시,,,,2022-11-25",
    # 另一个地点，强원도 写法
    "6,드라마,테스트극,주문진 방파제,방파제,,,,,강원도 강릉시 주문진읍,37.89,128.83,,2022-11-25",
]


def write_csv(encoding):
    f = tempfile.NamedTemporaryFile("wb", suffix=".csv", delete=False)
    f.write((HEADER + "\n".join(ROWS) + "\n").encode(encoding))
    f.close()
    return f.name


class ImportTests(unittest.TestCase):
    def test_reads_utf8_and_cp949(self):
        for encoding in ("utf-8-sig", "cp949"):
            rows = g.read_csv(write_csv(encoding))
            self.assertEqual(len(rows), 6, encoding)
            self.assertEqual(rows[0]["제목"], "테스트극")

    def test_normalize_skips_and_counts(self):
        items, skipped = g.normalize(g.read_csv(write_csv("utf-8-sig")))
        self.assertEqual(len(items), 3)
        self.assertEqual(skipped, {"not_drama": 1, "no_title_or_place": 0, "bad_coords": 2})

    def test_region_and_category(self):
        self.assertEqual(g.parse_address("강원도 강릉시 주문진읍"), ("강원특별자치도", "강릉시"))
        self.assertEqual(g.parse_address("서울특별시 중구 세종대로 99"), ("서울특별시", "중구"))
        self.assertEqual(g.parse_address("퀘벡"), ("", ""))
        self.assertEqual(g.category_of("방파제", "주문진 방파제"), "beach")
        self.assertEqual(g.category_of("카페", "x"), "cafe")
        self.assertEqual(g.category_of("기타", "y"), "other")

    def test_slug_is_stable_and_distinguishes_places(self):
        a = g.location_slug("카페", 37.5, 126.9)
        self.assertEqual(a, g.location_slug("카페", 37.5, 126.9))
        self.assertNotEqual(a, g.location_slug("카페", 37.6, 126.9))
        self.assertNotEqual(a, g.location_slug("다른곳", 37.5, 126.9))

    def test_sql_escapes_quotes(self):
        self.assertEqual(g.sql("a'b"), "'a''b'")
        self.assertEqual(g.sql(""), "null")
        self.assertEqual(g.sql(None), "null")

    def test_stage_sql_only_touches_staging_table(self):
        items, _ = g.normalize(g.read_csv(write_csv("utf-8-sig")))
        text = g.stage_sql(items)
        self.assertIn("kr_media_locations_raw", text)
        self.assertNotIn("drama_scenes", text)
        self.assertNotIn("verified", text)
        self.assertIn("설명 ''A''", text)
        self.assertEqual(text.count("insert into"), 3)

    def test_promote_sql_is_pending_and_dedupes_locations(self):
        items, _ = g.normalize(g.read_csv(write_csv("utf-8-sig")))
        text = g.promote_sql(items, "테스트극", 99999, "test-drama")
        self.assertEqual(text.count("insert into public.kr_locations"), 2)
        self.assertEqual(text.count("insert into public.drama_scenes"), 3)
        self.assertIn("'pending'", text)
        self.assertNotIn("'verified'", text)
        self.assertIn("강원특별자치도", text)
        self.assertIn("data.go.kr/data/15111405", text)

    def test_promote_unknown_title_exits(self):
        items, _ = g.normalize(g.read_csv(write_csv("utf-8-sig")))
        with self.assertRaises(SystemExit):
            g.promote_sql(items, "없는극", 1, "x")

    def test_cli_end_to_end(self):
        out = os.path.join(tempfile.mkdtemp(), "o", "stage.sql")
        g.main(["stage", "--csv", write_csv("utf-8-sig"), "--out", out])
        self.assertTrue(open(out, encoding="utf-8").read().startswith("--"))


if __name__ == "__main__":
    unittest.main()
