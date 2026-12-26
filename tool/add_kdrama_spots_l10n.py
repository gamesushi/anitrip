#!/usr/bin/env python3
"""Adds the K-Drama filming-location list l10n keys (text append, keeps .arb layout)."""
import importlib.util
import json
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("base", HERE / "add_kdrama_search_l10n.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
t = base.t

base.T = {
    "kdramaSpotsTitle": t("取景地", "取景地", "Filming locations", "ロケ地", "촬영지", "Localizaciones", "Lieux de tournage", "Location", "Locais de filmagem", "Места съёмок", "สถานที่ถ่ายทำ", "Địa điểm quay", "Lokasi penggambaran"),
    "kdramaEpisodeShort": t("第 {n} 集", "第 {n} 集", "Ep. {n}", "第{n}話", "{n}화", "Ep. {n}", "Ép. {n}", "Ep. {n}", "Ep. {n}", "Серия {n}", "ตอนที่ {n}", "Tập {n}", "Ep. {n}"),
    "kdramaSpotsEmpty": t("还没有核实过的取景地。", "還沒有核實過的取景地。", "No verified locations yet.", "確認済みのロケ地はまだありません。", "확인된 촬영지가 아직 없습니다.", "Aún no hay localizaciones verificadas.", "Aucun lieu vérifié pour l'instant.", "Ancora nessuna location verificata.", "Ainda não há locais verificados.", "Проверенных мест пока нет.", "ยังไม่มีสถานที่ที่ตรวจสอบแล้ว", "Chưa có địa điểm nào được xác minh.", "Belum ada lokasi yang disahkan."),
}
base.PLACEHOLDERS = {"kdramaEpisodeShort": {"n": "int"}}

if __name__ == "__main__":
    base.main()
