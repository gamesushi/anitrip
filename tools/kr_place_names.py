#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
把韩文地点名的中文翻译写成 SQL。翻译由 AI 完成，这里只负责筛选和生成。

只采用"整个名字都译成中文（译文里没有韩文）"的翻译：
  - 中韩混合的（"장한평站"、"재인瀑布"）读起来比原名还怪，还容易译错（"시작점"被译成"开始店"），不采用。
  - 原样保留的不用改。
只更新 name 还等于韩文名的地点（人工改过中文名的不会被覆盖）；name_ko 永远保持韩文，导航用它。

  python3 tools/kr_place_names.py --translations tools/data/place_names_zh.json --out out/place_names.sql
  # 或者从一批 in_N.json / out_N.json 合并：
  python3 tools/kr_place_names.py --merge-dir <目录> --save tools/data/place_names_zh.json
"""
import argparse
import glob
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import kr_gov_import as g  # noqa: E402

HANGUL = re.compile(r"[가-힣ㄱ-ㅎㅏ-ㅣ]")


def usable(ko, zh):
    """这条翻译能不能采用。"""
    zh = (zh or "").strip()
    return (
        bool(zh)
        and zh != ko
        and bool(HANGUL.search(ko))
        and not HANGUL.search(zh)
        and len(zh) <= len(ko) * 4 + 12
        and "\n" not in zh
    )


def pick(translations):
    return {ko: zh.strip() for ko, zh in translations.items() if usable(ko, zh)}


def merge_dir(path):
    merged = {}
    for out_file in sorted(glob.glob(os.path.join(path, "out_*.json"))):
        in_file = out_file.replace("out_", "in_")
        with open(in_file, encoding="utf-8") as f:
            wanted = set(json.load(f))
        with open(out_file, encoding="utf-8") as f:
            data = json.load(f)
        missing = wanted - set(data)
        if missing:
            raise SystemExit(f"{out_file} 缺 {len(missing)} 条")
        merged.update({k: v for k, v in data.items() if k in wanted})
    return merged


def build_sql(mapping, chunk=400):
    items = sorted(mapping.items())
    parts = ["-- 由 tools/kr_place_names.py 生成：地点的中文名。只改 name 还等于韩文名的行。可重复执行。", "begin;"]
    for i in range(0, len(items), chunk):
        rows = ",\n".join("(%s, %s)" % (g.sql(ko), g.sql(zh)) for ko, zh in items[i:i + chunk])
        parts.append(
            "update public.kr_locations l set name = v.zh\n"
            "from (values\n" + rows + "\n) as v(ko, zh)\n"
            "where l.name_ko = v.ko and l.name = l.name_ko;"
        )
    parts.append("commit;")
    return "\n".join(parts) + "\n"


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--merge-dir")
    parser.add_argument("--save")
    parser.add_argument("--translations")
    parser.add_argument("--out")
    args = parser.parse_args(argv)

    if args.merge_dir:
        merged = merge_dir(args.merge_dir)
        chosen = pick(merged)
        print(f"合并 {len(merged)} 条，采用 {len(chosen)} 条（全中文），其余保持韩文")
        if args.save:
            os.makedirs(os.path.dirname(os.path.abspath(args.save)), exist_ok=True)
            with open(args.save, "w", encoding="utf-8") as f:
                json.dump(chosen, f, ensure_ascii=False, indent=0, sort_keys=True)
            print(f"已存 {args.save}")
    if args.translations and args.out:
        with open(args.translations, encoding="utf-8") as f:
            mapping = pick(json.load(f))
        os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
        with open(args.out, "w", encoding="utf-8") as f:
            f.write(build_sql(mapping))
        print(f"{len(mapping)} 条 → {args.out}")


if __name__ == "__main__":
    main()
