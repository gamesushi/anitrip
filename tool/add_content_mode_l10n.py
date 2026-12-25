#!/usr/bin/env python3
"""Adds the Anime / K-Drama content-mode l10n keys to every lib/l10n/app_*.arb file."""
import json
import pathlib

L10N = pathlib.Path(__file__).resolve().parent.parent / "lib" / "l10n"
LANGS = ["zh", "zh_Hant", "en", "ja", "ko", "es", "fr", "it", "pt", "ru", "th", "vi", "ms"]


def t(*vals):
    return dict(zip(LANGS, vals))


T = {
    "modeAnime": t("动漫", "動漫", "Anime", "アニメ", "애니", "Anime", "Anime", "Anime", "Anime", "Аниме", "อนิเมะ", "Anime", "Anime"),
    "modeKDrama": t("韩剧", "韓劇", "K-Drama", "韓国ドラマ", "한국 드라마", "K-Drama", "K-Drama", "K-Drama", "K-Drama", "К-драма", "ซีรีส์เกาหลี", "Phim Hàn", "K-Drama"),
    "kdramaHeroTitle": t("韩剧圣地巡礼", "韓劇聖地巡禮", "K-Drama Pilgrimage", "韓国ドラマ聖地巡礼", "한국 드라마 성지순례", "Peregrinación K-Drama", "Pèlerinage K-Drama", "Pellegrinaggio K-Drama", "Peregrinação K-Drama", "Паломничество К-драм", "ตามรอยซีรีส์เกาหลี", "Hành hương phim Hàn", "Ziarah K-Drama"),
    "kdramaHeroSubtitle": t(
        "走进你喜欢的韩剧里的那些地方。", "走進你喜歡的韓劇裡的那些地方。",
        "Visit the places behind your favorite Korean dramas.", "お気に入りの韓国ドラマの舞台を訪ねよう。",
        "좋아하는 한국 드라마의 촬영지를 찾아가 보세요.", "Visita los lugares de tus dramas coreanos favoritos.",
        "Visitez les lieux de vos dramas coréens préférés.", "Visita i luoghi dei tuoi drama coreani preferiti.",
        "Visite os lugares dos seus doramas coreanos favoritos.", "Посетите места из ваших любимых корейских дорам.",
        "ไปเยือนสถานที่จากซีรีส์เกาหลีที่คุณชอบ", "Ghé thăm những nơi trong bộ phim Hàn bạn yêu thích.",
        "Lawati lokasi drama Korea kegemaran anda."),
    "kdramaComingSoon": t(
        "韩剧取景地正在逐个核实，核实过的地点会陆续上线。", "韓劇取景地正在逐個核實，核實過的地點會陸續上線。",
        "Filming locations are being verified one by one. Checked places will appear here soon.",
        "ロケ地を一つずつ確認中です。確認できた場所から順に公開します。",
        "촬영지를 하나씩 확인하고 있습니다. 확인된 곳부터 차례로 공개됩니다.",
        "Estamos verificando las localizaciones una a una. Las confirmadas aparecerán pronto.",
        "Les lieux de tournage sont vérifiés un par un. Ceux qui sont confirmés arriveront bientôt.",
        "Stiamo verificando le location una per una. Quelle confermate arriveranno presto.",
        "Os locais de filmagem estão sendo verificados um a um. Os confirmados aparecerão em breve.",
        "Места съёмок проверяются по одному. Подтверждённые скоро появятся здесь.",
        "กำลังตรวจสอบสถานที่ถ่ายทำทีละแห่ง แห่งที่ยืนยันแล้วจะทยอยเปิดให้ดู",
        "Các địa điểm quay phim đang được xác minh từng nơi. Nơi đã xác minh sẽ sớm xuất hiện.",
        "Lokasi penggambaran sedang disahkan satu demi satu. Yang disahkan akan muncul tidak lama lagi."),
    "kdramaRegionsTitle": t("地区探索", "地區探索", "Explore by region", "エリアから探す", "지역별 탐색", "Explorar por región", "Explorer par région", "Esplora per regione", "Explorar por região", "По регионам", "สำรวจตามภูมิภาค", "Khám phá theo vùng", "Terokai ikut wilayah"),
    "regionSeoul": t("首尔", "首爾", "Seoul", "ソウル", "서울", "Seúl", "Séoul", "Seul", "Seul", "Сеул", "โซล", "Seoul", "Seoul"),
    "regionBusan": t("釜山", "釜山", "Busan", "釜山", "부산", "Busan", "Busan", "Busan", "Busan", "Пусан", "ปูซาน", "Busan", "Busan"),
    "regionIncheon": t("仁川", "仁川", "Incheon", "仁川", "인천", "Incheon", "Incheon", "Incheon", "Incheon", "Инчхон", "อินชอน", "Incheon", "Incheon"),
    "regionGangwon": t("江原", "江原", "Gangwon", "江原", "강원", "Gangwon", "Gangwon", "Gangwon", "Gangwon", "Канвон", "คังวอน", "Gangwon", "Gangwon"),
    "regionGyeonggi": t("京畿", "京畿", "Gyeonggi", "京畿", "경기", "Gyeonggi", "Gyeonggi", "Gyeonggi", "Gyeonggi", "Кёнгидо", "คยองกี", "Gyeonggi", "Gyeonggi"),
    "regionJeju": t("济州", "濟州", "Jeju", "済州", "제주", "Jeju", "Jeju", "Jeju", "Jeju", "Чеджу", "เชจู", "Jeju", "Jeju"),
}


def main() -> None:
    for path in sorted(L10N.glob("app_*.arb")):
        lang = path.stem[len("app_"):]
        data = json.loads(path.read_text(encoding="utf-8"))
        for key, texts in T.items():
            if key not in data:
                data[key] = texts[lang]
        path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        print("updated", path.name)


if __name__ == "__main__":
    main()
