# LaunchNest badge proxy

Cloudflare Worker on `slowth.app/badge/*`. The English home page footer loads
`https://slowth.app/badge/launchnest.svg`; the Worker fetches the badge from
launchnest.io and caches it for a day. Visitors' browsers never contact
LaunchNest, which sees only Cloudflare's IP and the `slowth.app badge proxy`
User-Agent. The footer link still points to `https://launchnest.io/p/slowth`.

Deploy before merging the footer change, or the badge shows as broken:

```sh
cd cloudflare/badge-proxy
npx wrangler login
npx wrangler deploy
curl -sI https://slowth.app/badge/launchnest.svg   # 200, image/svg+xml
```

The upstream URL in `worker.js` must stay in step with the badge style; the
footer markup lives in `LAUNCHNEST_BADGE` in `scripts/render_slowth.py`.
