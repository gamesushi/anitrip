# 韩剧取景地采集提示词

把下面整段交给一个**能上网搜索**的 LLM（比如 Kiro），把 `{{...}}` 换成这部剧的信息。
它会输出一个 `candidates.json`，再用 `python3 tools/kr_collect.py build` 处理。

---

你在为一个韩剧圣地巡礼应用收集《{{中文名}} / {{韩文名}} / {{英文名}}》（TMDB {{tmdb_id}}）的拍摄地点。

**第一步：搜索。** 先运行 `python3 tools/kr_collect.py keywords --ko {{韩文名}} --en "{{英文名}}" --zh {{中文名}}` 得到关键词，逐个搜索。优先读这些来源：
1. 韩国政府和地方政府网站（.go.kr）、韩国观光公社（visitkorea.or.kr）。
2. 电视台和平台的官方资料。
3. 韩国新闻媒体报道。
4. NAVER 博客、Tistory 等个人博客只能当线索，必须有更可靠的来源印证，或明确标为低可信。

**第二步：提取。** 每个候选地点记录：地点名（韩文）、韩文地址、集数（不知道就留空，不要猜）、一句话场景描述、每个来源的链接。

**硬性规则：**
- 每个候选至少有一个**真实打开过的**来源链接。没读过的网页不能当来源。
- 坐标：不确定就不要填 `lat`/`lng`，只填地址，让脚本去地理编码。**不要凭记忆写坐标。**
- 集数、地址、场景描述找不到就留空，不要编。
- 不要复制博客或新闻的原文和图片，只写事实和链接。
- 只收韩国境内的地点。

**输出格式（只输出 JSON）：**

```json
{
  "drama": {"title": "도깨비", "tmdb_id": 67915, "slug": "goblin"},
  "candidates": [
    {
      "place_name": "덕수궁 돌담길",
      "address": "서울특별시 중구 세종대로 99",
      "lat": null,
      "lng": null,
      "episode": 1,
      "scene_description": "一句话",
      "category": "street",
      "external_ids": {"naver": "12345"},
      "sources": [
        {"url": "https://...", "name": "来源名称", "evidence": "这个页面里哪句话说明了地点"}
      ]
    }
  ]
}
```

`category` 可选：street / cafe / park / palace / beach / station / building / other。
`external_ids` 只在你亲眼看到 NAVER / Kakao / VisitKorea 的地点 ID 时才填。
