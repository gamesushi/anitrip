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
    "krShotReference": t("同机位参考", "同機位參考", "Shot reference", "構図の参考", "구도 참고", "Encuadre de referencia", "Cadrage de référence", "Inquadratura di riferimento", "Enquadramento de referência", "Образец кадра", "ภาพอ้างอิงมุมกล้อง", "Góc máy tham khảo", "Rujukan sudut kamera"),
    "krArtworkOnly": t("剧照仅供浏览，尚未核实此处机位", "劇照僅供瀏覽，尚未核實此處機位", "Drama still · Camera angle unverified here", "作品の場面写真・この場所の構図は未確認です", "드라마 스틸컷 · 이 장소의 구도는 미확인", "Fotograma de la serie · Ángulo sin verificar aquí", "Image de la série · Angle non vérifié ici", "Fotogramma della serie · Inquadratura non verificata", "Cena da série · Ângulo não confirmado aqui", "Кадр сериала · Ракурс здесь не проверен", "ภาพจากซีรีส์ · ยังไม่ยืนยันมุมถ่ายที่นี่", "Ảnh phim · Chưa xác minh góc chụp tại đây", "Gambar drama · Sudut belum disahkan di sini"),
    "krNoMatchingFrames": t("当前筛选没有已核实机位", "目前篩選沒有已核實機位", "No verified shots for these filters", "この条件に合う確認済みの構図はありません", "이 조건에 맞는 확인된 촬영 구도가 없어요", "Sin tomas verificadas con estos filtros", "Aucun plan vérifié pour ces filtres", "Nessuna inquadratura verificata con questi filtri", "Nenhuma cena verificada com estes filtros", "Нет проверенных ракурсов по этим фильтрам", "ไม่มีมุมถ่ายที่ยืนยันแล้วตามตัวกรองนี้", "Không có góc chụp đã xác minh cho bộ lọc này", "Tiada sudut disahkan untuk penapis ini"),
    "kdramaStillsTitle": t("剧照", "劇照", "Stills", "場面写真", "스틸컷", "Fotogramas", "Photos du drama", "Fotogrammi", "Fotos de cena", "Кадры", "ภาพนิ่ง", "Ảnh trong phim", "Gambar pegun"),
    "kdramaEpisodeStill": t("第 {n} 集画面", "第 {n} 集畫面", "Episode {n} still", "第{n}話の場面", "{n}화 장면", "Fotograma del ep. {n}", "Image de l'ép. {n}", "Fotogramma ep. {n}", "Cena do ep. {n}", "Кадр из серии {n}", "ภาพจากตอนที่ {n}", "Cảnh tập {n}", "Gambar ep. {n}"),
    "kdramaPoster": t("海报", "海報", "Poster", "ポスター", "포스터", "Póster", "Affiche", "Locandina", "Pôster", "Постер", "โปสเตอร์", "Áp phích", "Poster"),
    "kdramaStillsNote": t("点击查看原图，到现场对齐画面中的地标。", "點選原圖，在現場對齊畫面中的地標。", "Tap for the full image and align landmarks on site.", "タップして原寸で表示し、現地で目印を合わせましょう。", "눌러서 원본을 보고 현장에서 배경을 맞춰 보세요.", "Toca para ver la imagen completa y alinear el fondo.", "Touchez pour agrandir et aligner les repères sur place.", "Tocca per ingrandire e allineare i punti di riferimento.", "Toque para ampliar e alinhar a paisagem no local.", "Откройте кадр и совместите ориентиры на месте.", "แตะเพื่อดูภาพเต็มและจัดแนวกับสถานที่จริง", "Chạm để xem ảnh gốc và căn theo cảnh thực.", "Ketik untuk melihat imej penuh dan sejajarkan latar di lokasi."),
    "krFramesOnly": t("只看有参考图的地点", "只看有參考圖的地點", "With reference only", "参考画像あり", "참고 사진 있는 곳만", "Con referencia", "Avec référence", "Con riferimento", "Com referência", "Только с кадром", "มีภาพอ้างอิง", "Có ảnh mẫu", "Dengan rujukan"),
    "krMatchShot": t("同机位拍摄", "同機位拍攝", "Match this shot", "同じ構図で撮影", "같은 구도로 촬영", "Recrear toma", "Recréer le plan", "Ricrea lo scatto", "Recriar cena", "Повторить кадр", "ถ่ายมุมเดียวกัน", "Chụp cùng góc", "Rakam sudut sama"),
    "krPickShot": t("选图对比拍摄", "選圖對比拍攝", "Choose a reference to shoot", "画像を選んで撮影", "사진 선택 후 촬영", "Elegir foto y disparar", "Choisir une photo et cadrer", "Scegli foto e scatta", "Escolher foto e fotografar", "Выбрать кадр и снять", "เลือกภาพแล้วถ่าย", "Chọn ảnh để chụp", "Pilih imej dan rakam"),
    "krShotPlanNote": t("拍摄时会将场景加入当前韩剧计划。", "拍攝時會將場景加入目前的韓劇計畫。", "Opening the camera adds this scene to your K-drama plan.", "撮影時に韓国ドラマのプランに追加されます。", "카메라를 열면 현재 한국 드라마 계획에 추가됩니다.", "La cámara añade la escena al plan de K-drama.", "La caméra ajoute la scène au circuit en cours.", "La fotocamera aggiunge la scena al piano corrente.", "A câmera adiciona a cena ao plano atual.", "При открытии камеры сцена добавится в план.", "เปิดกล้องเพื่อเพิ่มฉากลงในแผนปัจจุบัน", "Mở máy ảnh sẽ thêm cảnh vào kế hoạch.", "Membuka kamera menambah adegan pada pelan."),
}
base.PLACEHOLDERS = {"kdramaEpisodeStill": {"n": "int"}}

if __name__ == "__main__":
    base.main()
