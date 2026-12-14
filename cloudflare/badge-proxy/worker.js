// Serves the LaunchNest badge from slowth.app so visitors' browsers never
// contact launchnest.io: LaunchNest sees only Cloudflare's IP, about once a day.
const UPSTREAM = "https://launchnest.io/api/badge/dr?domain=slowth.app&style=tiny&shape=rect&color=light";
const PATH = "/badge/launchnest.svg";
const MAX_AGE = 86400;

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    if (url.pathname !== PATH) return new Response("Not found", { status: 404 });
    if (request.method !== "GET" && request.method !== "HEAD") {
      return new Response("Method not allowed", { status: 405, headers: { Allow: "GET, HEAD" } });
    }

    // One cache key for everyone: query strings and visitor headers never reach upstream.
    const key = new Request(`https://slowth.app${PATH}`);
    const cache = caches.default;
    const cached = await cache.match(key);
    if (cached) return cached;

    const upstream = await fetch(UPSTREAM, { headers: { "User-Agent": "slowth.app badge proxy" } });
    const type = upstream.headers.get("Content-Type") || "";
    if (!upstream.ok || !type.startsWith("image/")) {
      return new Response("Badge unavailable", { status: 502, headers: { "Cache-Control": "no-store" } });
    }

    const response = new Response(upstream.body, {
      headers: {
        "Content-Type": type,
        "Cache-Control": `public, max-age=${MAX_AGE}`,
        "X-Content-Type-Options": "nosniff",
        // The SVG is only ever shown via <img>; forbid scripts if opened directly.
        "Content-Security-Policy": "default-src 'none'; style-src 'unsafe-inline'; img-src data:",
      },
    });
    ctx.waitUntil(cache.put(key, response.clone()));
    return response;
  },
};
