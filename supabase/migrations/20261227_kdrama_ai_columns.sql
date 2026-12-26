-- AI 采集的场景要记置信度和来源方式，方便审核时先看最不确定的。
-- 可重复执行；不改动已有数据。

alter table public.drama_scenes
  add column if not exists ai_confidence real check (ai_confidence between 0 and 1),
  add column if not exists collected_by text not null default 'manual'
    check (collected_by in ('manual','gov_data','ai'));

-- 审核队列：待核实的场景，AI 采集的、置信度低的排在前面。只给 service role / 控制台用。
create or replace view public.kr_review_queue as
select s.id as scene_id,
       d.title as drama,
       l.name_ko as place,
       l.address_ko as address,
       l.latitude, l.longitude,
       s.episode_number,
       s.collected_by,
       s.ai_confidence,
       (select count(*) from public.location_sources x where x.location_id = l.id) as source_count
from public.drama_scenes s
join public.dramas d on d.id = s.drama_id
join public.kr_locations l on l.id = s.location_id
where s.verification_status in ('pending', 'needs_update')
order by s.ai_confidence asc nulls first, d.title;

-- 视图默认按创建者权限执行，会绕过行级安全；不要让 App 角色读它。
revoke all on public.kr_review_queue from anon, authenticated;
