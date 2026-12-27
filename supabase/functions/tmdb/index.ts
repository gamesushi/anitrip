// TMDB 代理：令牌只放在 Supabase Secrets（TMDB_TOKEN），App 里没有令牌。
// 部署：supabase functions deploy tmdb --no-verify-jwt
//   必须带 --no-verify-jwt：网页版的 CORS 预检请求不带登录信息，默认会被网关拒绝。
//   函数只读公开数据、只放行两类路径，结果缓存一天。
// App 调用：GET {SUPABASE_URL}/functions/v1/tmdb?path=/search/tv&query=도깨비&language=ko-KR
//   需带 apikey / Authorization: Bearer <anon key>（Supabase 默认校验）。
// 只放行读取作品用的两类路径，其它一律拒绝。

const ALLOWED = [/^\/search\/tv$/, /^\/tv\/\d+$/, /^\/tv\/\d+\/season\/\d+$/];
const ALLOWED_PARAMS = new Set([
  "query",
  "language",
  "include_adult",
  "append_to_response",
  "page",
  "include_image_language",
]);

// 网页版 App 在浏览器里调用，需要 CORS。函数里没有任何秘密，数据本来就是公开的，所以允许任意来源。
const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  if (req.method !== "GET") {
    return new Response("method not allowed", { status: 405, headers: CORS });
  }

  const token = Deno.env.get("TMDB_TOKEN");
  if (!token) return new Response("TMDB_TOKEN is not set", { status: 500, headers: CORS });

  const incoming = new URL(req.url);
  const path = incoming.searchParams.get("path") ?? "";
  if (!ALLOWED.some((re) => re.test(path))) {
    return new Response("path not allowed", { status: 400, headers: CORS });
  }

  const upstream = new URL(`https://api.themoviedb.org/3${path}`);
  for (const [key, value] of incoming.searchParams) {
    if (key !== "path" && ALLOWED_PARAMS.has(key)) upstream.searchParams.set(key, value);
  }

  const res = await fetch(upstream, {
    headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
  });
  return new Response(res.body, {
    status: res.status,
    headers: {
      ...CORS,
      "Content-Type": "application/json",
      // 作品信息变化慢，让 CDN 和 App 缓存一天
      "Cache-Control": res.ok ? "public, max-age=86400" : "no-store",
    },
  });
});
