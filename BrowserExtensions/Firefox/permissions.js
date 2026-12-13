(function () {
  // Firefox-only background helper. In Firefox MV3, host permissions are
  // opt-in: without them content scripts and redirects silently do nothing.
  // Ask once after install/update, and again on startup while they are missing.
  const api = (typeof browser !== "undefined" ? browser : chrome);
  const origins = () => (api.runtime.getManifest().host_permissions || []);

  async function hasAccess() {
    try { return await api.permissions.contains({ origins: origins() }); }
    catch (_) { return true; }
  }

  async function askIfMissing() {
    if (await hasAccess()) return;
    const url = api.runtime.getURL("permissions.html");
    const open = await api.tabs.query({ url });
    if (open.length) return;
    await api.tabs.create({ url });
  }

  api.runtime.onInstalled.addListener(() => { void askIfMissing(); });
  api.runtime.onStartup?.addListener(() => { void askIfMissing(); });

  globalThis.Unscroll = globalThis.Unscroll || {};
  globalThis.Unscroll.firefoxPermissions = { hasAccess, askIfMissing };
})();
