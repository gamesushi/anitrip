#!/usr/bin/env python3
"""Adds the K-Drama search / detail l10n keys to every lib/l10n/app_*.arb file.

Appends as text so existing formatting in each .arb is left alone."""
import json
import pathlib

L10N = pathlib.Path(__file__).resolve().parent.parent / "lib" / "l10n"
LANGS = ["zh", "zh_Hant", "en", "ja", "ko", "es", "fr", "it", "pt", "ru", "th", "vi", "ms"]


def t(*vals):
    return dict(zip(LANGS, vals))


T = {
    "kdramaSearchHint": t("搜索韩剧（韩文、英文、中文都行）", "搜尋韓劇（韓文、英文、中文都可以）", "Search K-dramas (Korean, English or Chinese)", "韓国ドラマを検索（韓国語・英語・中国語）", "한국 드라마 검색 (한국어·영어·중국어)", "Buscar K-dramas (coreano, inglés o chino)", "Rechercher un drama coréen (coréen, anglais ou chinois)", "Cerca drama coreani (coreano, inglese o cinese)", "Buscar doramas coreanos (coreano, inglês ou chinês)", "Поиск корейских дорам (корейский, английский, китайский)", "ค้นหาซีรีส์เกาหลี (เกาหลี อังกฤษ จีน)", "Tìm phim Hàn (tiếng Hàn, Anh hoặc Trung)", "Cari drama Korea (Korea, Inggeris atau Cina)"),
    "kdramaTokenMissing": t("还没有配置 TMDB 访问令牌，暂时不能搜索韩剧。", "尚未設定 TMDB 存取權杖，暫時無法搜尋韓劇。", "The TMDB access token is not set, so K-drama search is unavailable.", "TMDB のアクセストークンが未設定のため、検索できません。", "TMDB 액세스 토큰이 설정되지 않아 검색할 수 없습니다.", "Falta el token de acceso de TMDB, así que no se puede buscar.", "Le jeton d'accès TMDB n'est pas configuré, la recherche est indisponible.", "Il token di accesso TMDB non è impostato, quindi la ricerca non è disponibile.", "O token de acesso do TMDB não está configurado, então a busca não está disponível.", "Токен доступа TMDB не задан, поиск недоступен.", "ยังไม่ได้ตั้งค่าโทเค็น TMDB จึงค้นหาไม่ได้", "Chưa cấu hình token TMDB nên chưa thể tìm phim.", "Token akses TMDB belum ditetapkan, carian tidak tersedia."),
    "kdramaNoResults": t("没有找到相关韩剧", "沒有找到相關韓劇", "No Korean dramas found", "該当する韓国ドラマが見つかりません", "해당하는 한국 드라마가 없습니다", "No se encontraron dramas coreanos", "Aucun drama coréen trouvé", "Nessun drama coreano trovato", "Nenhum dorama coreano encontrado", "Корейские дорамы не найдены", "ไม่พบซีรีส์เกาหลี", "Không tìm thấy phim Hàn", "Tiada drama Korea ditemui"),
    "kdramaSearchFailed": t("搜索失败，请稍后再试", "搜尋失敗，請稍後再試", "Search failed. Please try again later.", "検索に失敗しました。しばらくしてからもう一度お試しください。", "검색에 실패했습니다. 잠시 후 다시 시도하세요.", "La búsqueda falló. Inténtalo más tarde.", "La recherche a échoué. Réessayez plus tard.", "Ricerca non riuscita. Riprova più tardi.", "A busca falhou. Tente novamente mais tarde.", "Не удалось выполнить поиск. Повторите позже.", "ค้นหาไม่สำเร็จ โปรดลองใหม่ภายหลัง", "Tìm kiếm thất bại, vui lòng thử lại sau.", "Carian gagal. Sila cuba lagi nanti."),
    "kdramaCastTitle": t("演员", "演員", "Cast", "キャスト", "출연", "Reparto", "Distribution", "Cast", "Elenco", "В ролях", "นักแสดง", "Diễn viên", "Pelakon"),
    "kdramaOverviewTitle": t("剧情简介", "劇情簡介", "Overview", "あらすじ", "줄거리", "Sinopsis", "Synopsis", "Trama", "Sinopse", "Описание", "เรื่องย่อ", "Nội dung", "Sinopsis"),
    "kdramaSpotsCount": t("已收录 {count} 处取景地", "已收錄 {count} 處取景地", "{count} filming locations added", "ロケ地 {count} か所を収録", "촬영지 {count}곳 등록", "{count} localizaciones añadidas", "{count} lieux de tournage ajoutés", "{count} location aggiunte", "{count} locais de filmagem adicionados", "Добавлено мест съёмок: {count}", "เพิ่มสถานที่ถ่ายทำแล้ว {count} แห่ง", "Đã thêm {count} địa điểm quay", "{count} lokasi penggambaran ditambah"),
    "kdramaTmdbCredit": t("作品信息和海报来自 TMDB。本应用使用 TMDB API，但未经 TMDB 认可或认证。", "作品資訊與海報來自 TMDB。本應用使用 TMDB API，但未經 TMDB 認可或認證。", "Series data and posters are from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB.", "作品情報とポスターは TMDB 提供です。本アプリは TMDB API を使用していますが、TMDB の承認・認証は受けていません。", "작품 정보와 포스터는 TMDB 제공입니다. 이 앱은 TMDB API를 사용하지만 TMDB의 보증이나 인증을 받은 것은 아닙니다.", "Los datos y pósters provienen de TMDB. Este producto usa la API de TMDB pero no está respaldado ni certificado por TMDB.", "Les données et affiches viennent de TMDB. Ce produit utilise l'API TMDB mais n'est ni approuvé ni certifié par TMDB.", "Dati e locandine provengono da TMDB. Questo prodotto usa l'API TMDB ma non è approvato né certificato da TMDB.", "Dados e pôsteres vêm do TMDB. Este produto usa a API do TMDB, mas não é endossado nem certificado pelo TMDB.", "Данные и постеры предоставлены TMDB. Продукт использует API TMDB, но не одобрен и не сертифицирован TMDB.", "ข้อมูลและโปสเตอร์มาจาก TMDB แอปนี้ใช้ TMDB API แต่ไม่ได้รับการรับรองจาก TMDB", "Dữ liệu và poster lấy từ TMDB. Sản phẩm dùng API của TMDB nhưng không được TMDB chứng nhận hay bảo trợ.", "Data dan poster daripada TMDB. Produk ini menggunakan API TMDB tetapi tidak disokong atau diperakui oleh TMDB.", ),
}

PLACEHOLDERS = {"kdramaSpotsCount": {"count": "int"}}


def main() -> None:
    for path in sorted(L10N.glob("app_*.arb")):
        lang = path.stem[len("app_"):]
        text = path.read_text(encoding="utf-8").rstrip()
        data = json.loads(text)
        assert text.endswith("}")
        add = ""
        for key, texts in T.items():
            if key in data:
                continue
            add += ",\n  %s: %s" % (json.dumps(key), json.dumps(texts[lang], ensure_ascii=False))
            if key in PLACEHOLDERS:
                ph = {n: {"type": k} for n, k in PLACEHOLDERS[key].items()}
                add += ',\n  %s: %s' % (json.dumps("@" + key), json.dumps({"placeholders": ph}))
        if add:
            path.write_text(text[:-1].rstrip() + add + "\n}\n", encoding="utf-8")
            json.loads(path.read_text(encoding="utf-8"))
        print("updated", path.name)


if __name__ == "__main__":
    main()
