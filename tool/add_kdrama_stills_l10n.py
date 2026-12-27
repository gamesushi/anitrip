#!/usr/bin/env python3
"""Adds the K-Drama stills l10n keys (text append, keeps .arb layout)."""
import importlib.util
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("base", HERE / "add_kdrama_search_l10n.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
t = base.t

base.T = {
    "kdramaStillsTitle": t("剧照", "劇照", "Stills", "場面写真", "스틸컷", "Fotogramas", "Photos du drama", "Fotogrammi", "Fotos de cena", "Кадры", "ภาพนิ่ง", "Ảnh trong phim", "Gambar pegun"),
    "kdramaEpisodeStill": t("第 {n} 集画面", "第 {n} 集畫面", "Episode {n} still", "第{n}話の場面", "{n}화 장면", "Fotograma del ep. {n}", "Image de l'ép. {n}", "Fotogramma ep. {n}", "Cena do ep. {n}", "Кадр из серии {n}", "ภาพจากตอนที่ {n}", "Cảnh tập {n}", "Gambar ep. {n}"),
    "kdramaStillsNote": t(
        "剧照来自 TMDB，是这一集的画面，不一定是这个地点。",
        "劇照來自 TMDB，是這一集的畫面，不一定是這個地點。",
        "Stills are from TMDB. An episode still shows that episode, not necessarily this place.",
        "場面写真は TMDB 提供です。その話の場面で、この場所とは限りません。",
        "스틸컷은 TMDB 제공이며, 해당 회차의 장면으로 이 장소가 아닐 수 있습니다.",
        "Los fotogramas son de TMDB. Muestran el episodio, no necesariamente este lugar.",
        "Les images viennent de TMDB. Elles montrent l'épisode, pas forcément ce lieu.",
        "I fotogrammi provengono da TMDB. Mostrano l'episodio, non per forza questo luogo.",
        "As imagens são do TMDB. Mostram o episódio, não necessariamente este lugar.",
        "Кадры из TMDB. Кадр серии показывает серию, а не обязательно это место.",
        "ภาพจาก TMDB เป็นภาพของตอนนั้น ไม่จำเป็นต้องเป็นสถานที่นี้",
        "Ảnh lấy từ TMDB, là cảnh của tập đó, không nhất thiết là địa điểm này.",
        "Gambar daripada TMDB. Ia menunjukkan episod itu, bukan semestinya tempat ini."),
}
base.PLACEHOLDERS = {"kdramaEpisodeStill": {"n": "int"}}

if __name__ == "__main__":
    base.main()
