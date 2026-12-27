# 账号、收藏同步与投稿：后端配置

App 端已经写好，用的是 [Supabase](https://supabase.com) 的 REST 接口（邮箱验证码登录、Postgres、Storage），没有引入 SDK。
没配置时，账号页显示「账号服务还没有配置」，收藏和投稿都只存在本机，其他功能不受影响。

## 1. 建项目

1. 在 Supabase 新建项目（免费档够用：5 万月活、500 MB 数据库、1 GB 文件）。
2. **Authentication → Providers → Email**：打开 Email，关闭「Confirm email」以外不用改。
3. **Authentication → Email Templates → Magic Link**：把正文改成显示验证码，例如：
   `你的 anitrip 登录验证码是 {{ .Token }}，10 分钟内有效。`
   （App 用 6 位验证码登录，不用点链接。）
4. 正式上线前在 **Authentication → SMTP Settings** 配自己的发信服务；Supabase 自带的发信每小时只有几封。

## 2. 建表（SQL Editor 里整段执行）

```sql
-- 收藏：每个用户一行，整份 JSON
create table public.favorites (
  user_id uuid primary key references auth.users on delete cascade,
  data jsonb not null default '{}'::jsonb,
  updated_at timestamptz not null default now()
);
alter table public.favorites enable row level security;
create policy "own favorites" on public.favorites
  for all using (auth.uid() = user_id) with check (auth.uid() = user_id);

-- 投稿
create table public.submissions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid references auth.users on delete set null,
  client_id text not null,
  name text not null check (char_length(name) between 1 and 60),
  work_title text not null check (char_length(work_title) between 1 and 80),
  bangumi_id bigint,
  lat double precision not null check (lat between -90 and 90),
  lng double precision not null check (lng between -180 and 180),
  episode text check (char_length(episode) <= 40),
  note text check (char_length(note) <= 300),
  photo_path text,
  status text not null default 'pending'
    check (status in ('pending', 'approved', 'rejected')),
  created_at timestamptz not null default now(),
  unique (user_id, client_id)
);
alter table public.submissions enable row level security;
-- 只能看自己的、只能以自己的身份新建、新建时只能是 pending
create policy "read own submissions" on public.submissions
  for select using (auth.uid() = user_id);
create policy "insert own submissions" on public.submissions
  for insert with check (auth.uid() = user_id and status = 'pending');
-- 没有 update / delete 策略：用户不能改审核结果。审核在后台用 service role 做。

-- 注销账号：删掉 auth 用户；收藏随之删除，投稿的 user_id 置空（匿名保留），
-- 未审核的投稿一起删除。
create or replace function public.delete_my_account()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  delete from public.submissions
    where user_id = auth.uid() and status = 'pending';
  delete from storage.objects
    where bucket_id = 'submission-photos'
      and (storage.foldername(name))[1] = auth.uid()::text;
  delete from auth.users where id = auth.uid();
end;
$$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;
```

### 采纳的投稿给所有人看（地图「社区投稿地点」图层）

```sql
-- 只露出地点信息，不露出投稿人和照片路径
create view public.public_spots as
  select id, name, work_title, bangumi_id, lat, lng, episode, note
  from public.submissions
  where status = 'approved';
grant select on public.public_spots to anon, authenticated;
```

App 每 6 小时最多读一次，读到的结果存在本机，离线也能显示。

## 3. 照片桶

**Storage → New bucket**：名字 `submission-photos`，**不公开**，大小上限 5 MB，类型 `image/jpeg`。然后执行：

```sql
create policy "upload own photos" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'submission-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
create policy "overwrite own photos" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'submission-photos'
    and (storage.foldername(name))[1] = auth.uid()::text
  );
```

## 4. 打包时填入地址

在 **Project Settings → API** 复制 Project URL 和 `anon` public key（这个 key 本来就是公开的，权限靠上面的 RLS 控制；**不要**用 `service_role` key）。

```bash
flutter build ipa \
  --dart-define=ANITRIP_SUPABASE_URL=https://xxxx.supabase.co \
  --dart-define=ANITRIP_SUPABASE_ANON_KEY=eyJ...
```

Xcode 直接运行时，在 Scheme → Run → Arguments 里加同样的 `--dart-define`，或用 `flutter run` 带上。

## 5. 审核投稿

在 **Table Editor → submissions** 里把 `status` 改成 `approved` 或 `rejected`，App 下次打开「我的投稿」就会显示结果。
照片在 Storage 里按 `用户id/本地id.jpg` 存放。改成 `approved` 的投稿会通过 `public_spots` 视图出现在所有人的地图上（紫色圆点，图层面板可关）。

## 6. 上架前要处理的

- **App Store 5.1.1(v)**：App 内能注册，就必须能在 App 内注销 —— 已做（账号页「注销账号」，调用 `delete_my_account`）。
- **隐私说明**：`docs/legal/privacy_policy.html` 已加邮箱、收藏、投稿三项；App Store Connect 的「App 隐私」问卷要同步勾选「电子邮件地址」「用户内容（照片）」「精确位置（投稿坐标）」，用途为「App 功能」，关联用户身份。
- **登录凭证**（access/refresh token）经 `flutter_secure_storage` 存放：iOS 进 Keychain（`unlocked_this_device`，备份恢复到新设备不迁移、需重新登录），Android 进 KeyStore 加密存储且已排除在备份/换机迁移之外。旧版本沙盒里的 `account.json` 会在首次启动时迁移进安全存储并删除。
- 只做了邮箱验证码登录。若以后加微信、Google 等第三方登录，App Store 要求同时提供「通过 Apple 登录」。

## 7. 韩剧板块（取景地和 TMDB 代理）

**建表**：在 SQL Editor 执行 `supabase/migrations/20261226_kdrama_schema.sql`（可重复执行，不动旧表）。App 只能读"已核实"的数据，写入只用 service role。

**示例数据**（可选）：执行 `supabase/seed/kdrama_goblin_pending.sql`。里面的地点都是 pending，坐标是粗略的，核实前 App 看不到。

**TMDB 代理**：令牌放在 Secrets（名字 `TMDB_TOKEN`），再部署函数：

```bash
supabase functions deploy tmdb --no-verify-jwt --project-ref 你的项目ID
```

部署后，App 不带 `--dart-define=TMDB_TOKEN` 也能搜索韩剧。

**核实一个地点**：对照官方来源确认地点和集数 → 在 NAVER 地图找准确坐标 → 更新 `kr_locations` 的坐标 → 在 `location_sources` 记来源 → 把 `drama_scenes.verification_status` 改成 `verified`。

## 8. 导入韩国政府的取景地数据

数据集：[한국문화정보원 미디어콘텐츠 영상 촬영지 데이터](https://www.data.go.kr/data/15111405/fileData.do)（使用不受限制，免费，约 1.5 万行，含坐标）。

1. 在 SQL Editor 执行 `supabase/migrations/20261226_kdrama_staging.sql`。
2. 拿数据，二选一：
   - 在上面的页面登录后点下载，得到 CSV。
   - 或在 data.go.kr 申请开放 API 的 serviceKey，放进环境变量 `DATA_GO_KR_KEY`。
3. 生成暂存 SQL，再到 SQL Editor 执行：

```bash
python3 tools/kr_gov_import.py stage --csv 下载的文件.csv --out out/stage.sql
```

4. 某部剧确定要上线时，查到它的 TMDB id，生成这部剧的"待核实"记录并执行：

```bash
python3 tools/kr_gov_import.py promote --csv 下载的文件.csv --title 도깨비 --tmdb 67915 --slug goblin --out out/goblin.sql
```

5. 逐个核实（见第 7 节），改成 `verified` 后 App 才看得到。

脚本会跳过：不是电视剧的行、没有坐标的行、坐标不在韩国的行。生成的是 SQL 文件，脚本自己不连数据库。

## 9. AI 采集取景地（Phase 5）

流程：LLM 搜索并提取 → 脚本检查、评分、去重 → 生成"待核实"SQL → 你在审核队列里逐个核实。

1. 在 SQL Editor 执行 `supabase/migrations/20261227_kdrama_ai_columns.sql`（给场景加置信度，建审核队列视图）。
2. 把 `tools/kr_collect_prompt.md` 里的提示词交给一个能上网搜索的 LLM（换上剧名和 TMDB id），让它输出 `candidates.json`。
3. （可选）导出已有地点，用来去重：在 SQL Editor 运行
   `select slug, name_ko, address_ko, latitude, longitude, '{}'::jsonb as external_ids from kr_locations;`，结果存成 JSON 数组 `existing.json`。
4. （可选）设置 NAVER 地理编码，用来核对坐标：环境变量 `NCP_KEY_ID`、`NCP_KEY`。
5. 运行：

```bash
python3 tools/kr_collect.py build --candidates candidates.json --existing existing.json --out-dir out/goblin
```

6. 看 `out/goblin/review.md`（按置信度从低到高），再在 SQL Editor 执行 `out/goblin/import.sql`。
7. 在 Table Editor 打开 `kr_review_queue` 视图，逐个核实：打开来源链接 → 在 NAVER 地图确认坐标 → 把 `drama_scenes.verification_status` 改成 `verified`。

规则：没有来源链接的候选会被拒绝；坐标不在韩国的会被拒绝；只有名字相同不会自动合并（要同一外部 ID、或同地址且 100 米内、或同名且 15 米内）；疑似重复会在来源说明里标出，由你判断。

## 10. SEO 页面和站点地图（韩剧板块）

应用是 Flutter 网页版，搜索引擎看不到里面的内容。`tools/gen_kdrama_seo.py` 会用同一份数据生成普通 HTML 页面：

| 地址 | 内容 |
|---|---|
| `/k-drama/` | 已收录的韩剧列表 |
| `/k-drama/title/<slug>/` | 作品页（TVSeries、ItemList、BreadcrumbList 结构化数据） |
| `/k-drama/location/<slug>/` | 地点页（TouristAttraction、坐标、NAVER/Kakao/Google 链接） |
| `/sitemap.xml`、`/robots.txt` | 站点地图 |

只读公开数据，数据库规则保证只会出现已核实的内容和已获许可的图片。每页都有 TMDB 声明和「数据来源与版权」链接。

**自动发布**：`.github/workflows/deploy-pages.yml` 在构建网页后运行它。到 GitHub 仓库 Settings → Secrets 里加两个：`ANITRIP_SUPABASE_URL`、`ANITRIP_SUPABASE_ANON_KEY`（都是公开的那个 anon key，不是 service_role）。没加的话只生成首页、robots 和 sitemap。

**手动**：

```bash
SUPABASE_URL=https://xxx.supabase.co SUPABASE_ANON_KEY=eyJ... python3 tools/gen_kdrama_seo.py --out build/web
```

上线后：去 [Google Search Console](https://search.google.com/search-console) 提交 `https://anitrip.pages.dev/sitemap.xml`，再用「富媒体搜索结果测试」抽查一个作品页。

## 11. 网页版读取数据

`.github/workflows/deploy-pages.yml` 构建网页时会把 `ANITRIP_SUPABASE_URL` 和 `ANITRIP_SUPABASE_ANON_KEY` 两个 secrets 传给 `flutter build web`（和第 10 节用的是同一对）。没配置时照常构建，网页版里账号、韩剧搜索和地图会显示"未配置"。

浏览器要直接调用 `tmdb` 函数，函数需要 CORS，并且要用 `--no-verify-jwt` 部署（见第 7 节），否则预检请求会被拒绝。函数已经带上 CORS。改完函数后要重新部署一次。

## 12. 首批 10 部韩剧（政府数据，待核实）

政府数据集**不用登录**，页面上的「다운로드」按钮直接下载 CSV（15034 行；其中电视剧 7334 行、800 部剧）。

```bash
# CSV 放在 data_raw/media_locations.csv（已加入 .gitignore）
python3 tools/kr_gov_import.py batch --csv data_raw/media_locations.csv \
    --map tools/data/batch1_dramas.json --out out/batch1.sql
```

`tools/data/batch1_dramas.json` 是 10 部剧的 TMDB 编号（用韩文原名精确匹配得到）。生成的 SQL 全是 `pending`，来源标为 `gov_data`，集数从说明文字里的「N회」提取。

## 13. 全量导入政府数据（673 部剧、约 2500 个地点）

三步，都是脚本，不用一段一段粘贴：

```bash
# 1. 给每个剧名找 TMDB 编号（经过你的 tmdb 函数；韩文原名完全一致才收）
python3 tools/kr_tmdb_match.py --csv data_raw/media_locations.csv --out data_raw/tmdb_match.json
# 2. 生成 SQL（out/all/01..04_import.sql 和 99_verify.sql）
python3 tools/kr_gov_bulk.py --csv data_raw/media_locations.csv --match data_raw/tmdb_match.json --out-dir out/all
# 3. 用 psql 执行（连接串在 Supabase 控制台 Connect → Session pooler）
export PATH="/opt/homebrew/opt/libpq/bin:$PATH"
for f in out/all/0*.sql; do psql "连接串" -v ON_ERROR_STOP=1 -q -f "$f" || break; done
```

- 导入的全是 `pending`。每个文件是一个事务，出错会整个回滚，可以重跑。
- 跳过的：没匹配到 TMDB 的（562 行）、有多个同名可能认错的（248 行）。
- `99_verify.sql`：批量核实。只检查坐标是否在地址所写的行政区内；明显错的标"需要更新"，认不出地区的保持待核实。
- 《鬼怪》没导入（数据里的剧名 도깨비 与 TMDB 原名不一致），库里已有手工核实的点。
