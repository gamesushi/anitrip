-- 韩剧圣地板块：增量迁移，不改动任何已有表。
-- 在 Supabase 控制台 SQL Editor 整段执行；可重复执行。
-- 规则：App（anon / authenticated）只能读"已核实"的数据；写入只用 service role。

create extension if not exists pgcrypto;

-- 核实状态：pending 待审核 / verified 已核实 / rejected 已驳回 / needs_update 需要更新
do $$ begin
  create type public.kr_verification as enum ('pending','verified','rejected','needs_update');
exception when duplicate_object then null; end $$;

-- 作品（来自 TMDB）
create table if not exists public.dramas (
  id uuid primary key default gen_random_uuid(),
  content_type text not null default 'k_drama'
    check (content_type in ('anime','k_drama','k_movie','k_pop','j_drama','movie','game')),
  tmdb_id integer not null unique,
  title text not null,
  original_title text,
  translated_title text,
  slug text not null unique,
  overview text,
  poster_path text,
  backdrop_path text,
  first_air_date date,
  original_language text,
  status text,
  tmdb_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.drama_episodes (
  id uuid primary key default gen_random_uuid(),
  drama_id uuid not null references public.dramas on delete cascade,
  season_number integer not null default 1,
  episode_number integer not null,
  episode_name text,
  air_date date,
  overview text,
  unique (drama_id, season_number, episode_number)
);

-- 地点（韩国取景地；表名带 kr_ 前缀，将来动漫地点上云再合并）
create table if not exists public.kr_locations (
  id uuid primary key default gen_random_uuid(),
  slug text not null unique,
  name text not null,
  name_ko text,
  name_en text,
  address text,
  address_ko text,
  latitude double precision not null check (latitude between -90 and 90),
  longitude double precision not null check (longitude between -180 and 180),
  country_code text not null default 'KR',
  region text,        -- 行政区：서울특별시 / 부산광역시 / 강원특별자치도 ...
  city text,
  category text,      -- street / cafe / park / palace / beach / station / building / other
  description text,
  opening_hours text,
  website text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists kr_locations_region_idx on public.kr_locations (region);
create index if not exists kr_locations_geo_idx on public.kr_locations (latitude, longitude);

-- 场景：作品 × 集数 × 地点（多对多，一个地点可出现在多部剧、多集里）
create table if not exists public.drama_scenes (
  id uuid primary key default gen_random_uuid(),
  drama_id uuid not null references public.dramas on delete cascade,
  episode_id uuid references public.drama_episodes on delete set null,
  episode_number integer,   -- 没有集表数据时，直接记集数
  location_id uuid not null references public.kr_locations on delete cascade,
  scene_title text,
  scene_description text,
  scene_timestamp text,
  verification_status public.kr_verification not null default 'pending',
  created_at timestamptz not null default now()
);
create index if not exists drama_scenes_drama_idx on public.drama_scenes (drama_id);
create index if not exists drama_scenes_location_idx on public.drama_scenes (location_id);

-- 图片：每张都要有来源和许可；来源不明的不公开
create table if not exists public.location_media (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.kr_locations on delete cascade,
  media_type text not null
    check (media_type in ('drama_screenshot','official_photo','tourism_photo','user_photo')),
  image_url text not null,
  thumbnail_url text,
  source_name text not null,
  source_url text,
  copyright_owner text,
  license_type text not null,
  attribution text,
  permission_status text not null default 'unknown'
    check (permission_status in ('unknown','granted','denied')),
  created_at timestamptz not null default now()
);

-- 来源与核验记录（只给后台看，不对外）
create table if not exists public.location_sources (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.kr_locations on delete cascade,
  source_name text not null,
  source_url text,
  source_type text not null
    check (source_type in ('government','tourism_agency','official_media','news','blog','other')),
  evidence_description text,
  verification_status public.kr_verification not null default 'pending',
  verified_at timestamptz,
  created_at timestamptz not null default now()
);

-- 第三方地点 ID
create table if not exists public.location_external_ids (
  id uuid primary key default gen_random_uuid(),
  location_id uuid not null references public.kr_locations on delete cascade,
  provider text not null check (provider in ('visitkorea','naver','kakao','osm')),
  external_id text not null,
  external_url text,
  unique (provider, external_id)
);

-- 行级安全：全部开启。App 只读已核实的数据。
alter table public.dramas enable row level security;
alter table public.drama_episodes enable row level security;
alter table public.kr_locations enable row level security;
alter table public.drama_scenes enable row level security;
alter table public.location_media enable row level security;
alter table public.location_sources enable row level security;
alter table public.location_external_ids enable row level security;

drop policy if exists "read dramas" on public.dramas;
create policy "read dramas" on public.dramas for select to anon, authenticated using (true);

drop policy if exists "read episodes" on public.drama_episodes;
create policy "read episodes" on public.drama_episodes for select to anon, authenticated using (true);

drop policy if exists "read verified scenes" on public.drama_scenes;
create policy "read verified scenes" on public.drama_scenes for select to anon, authenticated
  using (verification_status = 'verified');

-- 地点：至少有一个已核实场景才对外
drop policy if exists "read verified locations" on public.kr_locations;
create policy "read verified locations" on public.kr_locations for select to anon, authenticated
  using (exists (
    select 1 from public.drama_scenes s
    where s.location_id = kr_locations.id and s.verification_status = 'verified'
  ));

-- 图片：已获许可，且所属地点已对外
drop policy if exists "read granted media" on public.location_media;
create policy "read granted media" on public.location_media for select to anon, authenticated
  using (permission_status = 'granted' and exists (
    select 1 from public.drama_scenes s
    where s.location_id = location_media.location_id and s.verification_status = 'verified'
  ));

drop policy if exists "read verified external ids" on public.location_external_ids;
create policy "read verified external ids" on public.location_external_ids for select to anon, authenticated
  using (exists (
    select 1 from public.drama_scenes s
    where s.location_id = location_external_ids.location_id and s.verification_status = 'verified'
  ));

-- location_sources 没有任何策略：App 读不到，只有 service role 能读写。
-- 所有表都没有 insert / update / delete 策略：App 不能写。
