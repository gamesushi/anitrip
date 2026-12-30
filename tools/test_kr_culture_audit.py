import json
import tempfile
import unittest
from pathlib import Path

from kr_culture_audit import annual_address, compare, old_address, read_annual
from kr_gov_import import location_slug


class AnnualPOITest(unittest.TestCase):
    def setUp(self):
        self.row = dict(POI_ID="17", POI_NM="세트장", LC_LA="35.6", LC_LO="126.4",
                        CTPRVN_NM="전북특별자치도", SIGNGU_NM="부안군",
                        RDNMADR_NM="궁항영상길", BULD_NO="91")

    def test_preview_and_csv(self):
        with tempfile.TemporaryDirectory() as tmp:
            preview = Path(tmp) / "sample"
            header = list(self.row)
            header[0] = "\ufeff" + header[0]
            preview.write_text(json.dumps({"data": [header, [f'"{v}"' for v in self.row.values()]]}))
            self.assertEqual(read_annual(preview), [self.row])
            full = Path(tmp) / "annual.csv"
            full.write_text(",".join(header) + "\n" + ",".join(self.row.values()))
            self.assertEqual(read_annual(full), [self.row])

    def test_do_not_merge_same_building_or_swap_axes(self):
        p = ("다른 장소", 35.6, 126.4)
        slug = location_slug(*p)
        addr = "전라북도 부안군 변산면 궁항영상길 91"
        self.assertEqual(annual_address(self.row), old_address(addr))
        self.assertNotEqual(annual_address(self.row), old_address(addr + "-2"))
        rows = [self.row, self.row, dict(self.row, LC_LO="35", LC_LA="126")]
        stats, results = compare(rows, {"app": {slug: p}, "old": {slug: p}},
                                 {("old", slug): {addr}})
        self.assertEqual(len(results), 1)
        self.assertEqual(stats["app"]["same_name_and_coords"], 0)
        self.assertEqual(stats["app"]["nearby_pois"][25], 1)
        self.assertEqual(stats["app"]["same_address"], 0)
        self.assertEqual(stats["old"]["same_address_within_250m"], 1)

    def test_same_name_far_apart_and_many_to_one(self):
        p = ("세트장", 35.6, 126.4)
        rows = [self.row, dict(self.row, POI_ID="18", LC_LA="35.6001"),
                dict(self.row, POI_ID="19", LC_LA="37.6")]
        stats, _ = compare(rows, {"app": {location_slug(*p): p}}, {})
        self.assertEqual(stats["app"]["same_name_and_coords"], 1)
        self.assertEqual(stats["app"]["places_within_100m"], 1)
        self.assertEqual(stats["app"]["nearby_pois"][100], 2)
