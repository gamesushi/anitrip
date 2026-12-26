#!/usr/bin/env python3
"""Adds the K-Drama map / navigation l10n keys (text append, keeps .arb layout)."""
import importlib.util
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("base", HERE / "add_kdrama_search_l10n.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
t = base.t

base.T = {
    "krAllDramas": t("全部韩剧", "全部韓劇", "All dramas", "すべてのドラマ", "모든 드라마", "Todos los dramas", "Tous les dramas", "Tutti i drama", "Todos os doramas", "Все дорамы", "ซีรีส์ทั้งหมด", "Tất cả phim", "Semua drama"),
    "krAllRegions": t("全部地区", "全部地區", "All regions", "すべてのエリア", "모든 지역", "Todas las regiones", "Toutes les régions", "Tutte le regioni", "Todas as regiões", "Все регионы", "ทุกภูมิภาค", "Tất cả vùng", "Semua wilayah"),
    "krViewOnMap": t("在地图查看", "在地圖查看", "View on map", "地図で見る", "지도에서 보기", "Ver en el mapa", "Voir sur la carte", "Vedi sulla mappa", "Ver no mapa", "Показать на карте", "ดูบนแผนที่", "Xem trên bản đồ", "Lihat di peta"),
    "krRouteButton": t("规划巡礼路线", "規劃巡禮路線", "Plan a route", "巡礼ルートを作る", "순례 경로 만들기", "Planificar ruta", "Planifier un itinéraire", "Pianifica un percorso", "Planejar rota", "Построить маршрут", "วางแผนเส้นทาง", "Lập lộ trình", "Rancang laluan"),
    "krRouteNote": t("按直线距离排顺序，不代表真实交通时间。", "按直線距離排順序，不代表真實交通時間。", "Stops are ordered by straight-line distance, not real travel time.", "直線距離で並べています。実際の移動時間ではありません。", "직선거리 순서이며 실제 이동 시간이 아닙니다.", "Ordenado por distancia en línea recta, no por tiempo real.", "Classé par distance à vol d'oiseau, pas par temps de trajet réel.", "Ordinato per distanza in linea retta, non per tempo reale.", "Ordenado por distância em linha reta, não pelo tempo real.", "Порядок по прямой, а не по реальному времени в пути.", "เรียงตามระยะทางเส้นตรง ไม่ใช่เวลาเดินทางจริง", "Sắp theo khoảng cách đường chim bay, không phải thời gian di chuyển thực.", "Disusun ikut jarak garis lurus, bukan masa perjalanan sebenar."),
    "krNavNaver": t("NAVER 地图", "NAVER 地圖", "NAVER Map", "NAVER マップ", "네이버 지도", "NAVER Map", "NAVER Map", "NAVER Map", "NAVER Map", "NAVER Map", "NAVER Map", "NAVER Map", "NAVER Map"),
    "krNavKakao": t("Kakao 地图", "Kakao 地圖", "Kakao Map", "Kakao マップ", "카카오맵", "Kakao Map", "Kakao Map", "Kakao Map", "Kakao Map", "Kakao Map", "Kakao Map", "Kakao Map", "Kakao Map"),
    "krNavGoogle": t("Google 地图", "Google 地圖", "Google Maps", "Google マップ", "구글 지도", "Google Maps", "Google Maps", "Google Maps", "Google Maps", "Google Maps", "Google Maps", "Google Maps", "Google Maps"),
    "krCopyAddress": t("复制地址", "複製地址", "Copy address", "住所をコピー", "주소 복사", "Copiar dirección", "Copier l'adresse", "Copia indirizzo", "Copiar endereço", "Копировать адрес", "คัดลอกที่อยู่", "Sao chép địa chỉ", "Salin alamat"),
    "krAddressCopied": t("地址已复制", "地址已複製", "Address copied", "住所をコピーしました", "주소를 복사했습니다", "Dirección copiada", "Adresse copiée", "Indirizzo copiato", "Endereço copiado", "Адрес скопирован", "คัดลอกที่อยู่แล้ว", "Đã sao chép địa chỉ", "Alamat disalin"),
    "krNoSpotsOnMap": t("韩国地图上还没有核实过的取景地。", "韓國地圖上還沒有核實過的取景地。", "No verified locations on the Korea map yet.", "韓国の確認済みロケ地はまだありません。", "한국 지도에 확인된 촬영지가 아직 없습니다.", "Aún no hay localizaciones verificadas en el mapa de Corea.", "Aucun lieu vérifié sur la carte de Corée pour l'instant.", "Ancora nessuna location verificata sulla mappa della Corea.", "Ainda não há locais verificados no mapa da Coreia.", "На карте Кореи пока нет проверенных мест.", "ยังไม่มีสถานที่ที่ตรวจสอบแล้วบนแผนที่เกาหลี", "Chưa có địa điểm nào được xác minh trên bản đồ Hàn Quốc.", "Belum ada lokasi yang disahkan di peta Korea."),
}
base.PLACEHOLDERS = {}

if __name__ == "__main__":
    base.main()
