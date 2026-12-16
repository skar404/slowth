(function () {
  // Insights counters for Safari and Slowth web apps. Counts are batched here
  // and handed to the native app, which stores them only if the user turned
  // Insights on (otherwise they are dropped). Nothing else leaves the device.
  const ns = (globalThis.Unscroll = globalThis.Unscroll || {});
  const api = (typeof browser !== "undefined" ? browser : chrome);

  const SITES = ["youtube", "instagram", "facebook", "x", "tiktok"];
  const KINDS = ["shorts", "feed", "redirect", "blocked"];
  const FLUSH_MS = 10000;
  let pending = {};
  let timer = null;

  function flushInsights() {
    if (timer) { clearTimeout(timer); timer = null; }
    const counts = pending;
    pending = {};
    if (!Object.keys(counts).length) return Promise.resolve(false);
    return new Promise((resolve) => {
      try {
        api.runtime.sendNativeMessage("application.id", { action: "recordInsights", counts }, () => {
          void api.runtime.lastError;
          resolve(true);
        });
      } catch (_) {
        resolve(false);
      }
    });
  }

  function countInsight(site, kind, count = 1) {
    if (!SITES.includes(site) || !KINDS.includes(kind)) return;
    const n = Math.min(1000, Math.floor(Number(count)));
    if (!(n > 0)) return;
    const key = "web." + site + "." + kind;
    pending[key] = (pending[key] || 0) + n;
    if (!timer) timer = setTimeout(flushInsights, FLUSH_MS);
  }

  if (api.runtime && api.runtime.onSuspend) {
    api.runtime.onSuspend.addListener(() => { void flushInsights(); });
  }

  ns.countInsight = countInsight;
  ns.flushInsights = flushInsights;
})();
