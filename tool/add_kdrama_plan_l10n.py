#!/usr/bin/env python3
"""Adds the K-Drama plan l10n keys (text append, keeps .arb layout)."""
import importlib.util
import pathlib

HERE = pathlib.Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("base", HERE / "add_kdrama_search_l10n.py")
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)
t = base.t

base.T = {
    "krAddToPlan": t("加入巡礼计划", "加入巡禮計畫", "Add to my trip", "巡礼プランに追加", "순례 계획에 추가", "Añadir a mi viaje", "Ajouter à mon voyage", "Aggiungi al viaggio", "Adicionar à viagem", "Добавить в поездку", "เพิ่มในแผนเดินทาง", "Thêm vào chuyến đi", "Tambah ke perjalanan"),
    "krAddedToPlan": t("已加入韩剧巡礼计划", "已加入韓劇巡禮計畫", "Added to your K-Drama trip", "韓国ドラマの巡礼プランに追加しました", "드라마 순례 계획에 추가했습니다", "Añadido a tu viaje K-Drama", "Ajouté à votre voyage K-Drama", "Aggiunto al viaggio K-Drama", "Adicionado à viagem K-Drama", "Добавлено в поездку по К-драмам", "เพิ่มในแผนตามรอยซีรีส์แล้ว", "Đã thêm vào chuyến đi phim Hàn", "Ditambah ke perjalanan K-Drama"),
    "krAddToPlanFailed": t("没能加入计划，请稍后再试", "沒能加入計畫，請稍後再試", "Could not add it. Please try again.", "追加できませんでした。もう一度お試しください。", "추가하지 못했습니다. 다시 시도하세요.", "No se pudo añadir. Inténtalo de nuevo.", "Ajout impossible. Réessayez.", "Impossibile aggiungere. Riprova.", "Não foi possível adicionar. Tente de novo.", "Не удалось добавить. Попробуйте ещё раз.", "เพิ่มไม่สำเร็จ โปรดลองอีกครั้ง", "Không thêm được. Vui lòng thử lại.", "Tidak dapat ditambah. Sila cuba lagi."),
    "krNotInKorea": t("你现在不在韩国，地图回到首尔", "你現在不在韓國，地圖回到首爾", "You are not in Korea, so the map shows Seoul.", "韓国にいないため、ソウルを表示します。", "한국에 있지 않아 서울을 보여 줍니다.", "No estás en Corea; el mapa muestra Seúl.", "Vous n'êtes pas en Corée : la carte montre Séoul.", "Non sei in Corea: la mappa mostra Seul.", "Você não está na Coreia; o mapa mostra Seul.", "Вы не в Корее, поэтому показан Сеул.", "คุณไม่ได้อยู่ในเกาหลี แผนที่จึงแสดงโซล", "Bạn không ở Hàn Quốc nên bản đồ hiển thị Seoul.", "Anda tidak di Korea, jadi peta menunjukkan Seoul."),
    "krPlanDefaultName": t("韩剧巡礼计划", "韓劇巡禮計畫", "K-Drama trip", "韓国ドラマ巡礼", "드라마 순례 계획", "Viaje K-Drama", "Voyage K-Drama", "Viaggio K-Drama", "Viagem K-Drama", "Поездка по К-драмам", "ทริปตามรอยซีรีส์", "Chuyến đi phim Hàn", "Perjalanan K-Drama"),
    "krPlanDefaultArea": t("韩国", "韓國", "Korea", "韓国", "한국", "Corea", "Corée", "Corea", "Coreia", "Корея", "เกาหลี", "Hàn Quốc", "Korea"),
}
base.PLACEHOLDERS = {}

if __name__ == "__main__":
    base.main()
