-- 政府开放数据的原始行（한국문화정보원 미디어콘텐츠 영상 촬영지 데이터，data.go.kr 15111405）。
-- 只是暂存：没有作品 ID、没有核实，所以不进 App 能读的表。
-- 开了行级安全且没有任何策略：App 读不到，只有 service role（控制台 / 导入脚本）能读写。

create table if not exists public.kr_media_locations_raw (
  id bigint generated always as identity primary key,
  dataset text not null default '15111405',
  source_id text not null,          -- 数据集里的"연번"
  media_type text,
  title text not null,
  place_name text not null,
  place_type text,
  description text,
  opening_hours text,
  break_time text,
  closed_days text,
  address text,
  latitude double precision,
  longitude double precision,
  phone text,
  last_written text,
  imported_at timestamptz not null default now(),
  unique (dataset, source_id)
);
create index if not exists kr_media_locations_raw_title_idx
  on public.kr_media_locations_raw (title);

alter table public.kr_media_locations_raw enable row level security;
