-- 示例数据：《孤单又灿烂的神－鬼怪》(TMDB 67915) 和两个候选取景地。
-- 全部是 pending（待核实），所以 App 看不到。核实后把下面的状态改成 verified。
-- 坐标说明：
--   德寿宫：OpenStreetMap 上德寿宫的位置，是宫的中心，不是石墙路的准确点。
--   注文津：OpenStreetMap 上注文津邑的中心，不是防波堤的准确点。必须换成准确坐标再核实。
-- 核实步骤：对照官方来源确认地点和集数 → 在 NAVER 地图找准确坐标 → 更新坐标 →
--   location_sources 里记来源 → drama_scenes.verification_status 改 verified。

insert into public.dramas (tmdb_id, title, original_title, translated_title, slug, original_language)
values (67915, '孤单又灿烂的神－鬼怪', '쓸쓸하고 찬란하神-도깨비', 'Guardian: The Lonely and Great God',
        'goblin', 'ko')
on conflict (tmdb_id) do nothing;

insert into public.kr_locations (slug, name, name_ko, name_en, region, city, category, latitude, longitude, description)
values
  ('deoksugung-stonewall-road', '德寿宫石墙路', '덕수궁 돌담길', 'Deoksugung Stone Wall Road',
   '서울특별시', '중구', 'street', 37.5661668, 126.9751703, '坐标是德寿宫中心，待换成石墙路的准确点'),
  ('jumunjin-breakwater', '注文津防波堤', '주문진 방파제', 'Jumunjin Breakwater',
   '강원특별자치도', '강릉시', 'beach', 37.8953624, 128.8314360, '坐标是注文津邑中心，待换成防波堤的准确点')
on conflict (slug) do nothing;

insert into public.drama_scenes (drama_id, location_id, scene_title, verification_status)
select d.id, l.id, s.title, 'pending'
from public.dramas d
join (values
  ('deoksugung-stonewall-road', '石墙路'),
  ('jumunjin-breakwater', '防波堤')
) as s(slug, title) on true
join public.kr_locations l on l.slug = s.slug
where d.tmdb_id = 67915
  and not exists (
    select 1 from public.drama_scenes x where x.drama_id = d.id and x.location_id = l.id
  );
