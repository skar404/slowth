(function () {
  const ns = globalThis.Unscroll;
  ns.i18n.localize();
  ns.i18n.setLocale(document.documentElement);
  const api = globalThis.browser || globalThis.chrome;
  const origins = api.runtime.getManifest().host_permissions || [];
  const ask = document.getElementById("ask");
  const done = document.getElementById("done");

  function show(granted) {
    ask.classList.toggle("hidden", granted);
    done.classList.toggle("hidden", !granted);
  }

  // Must run inside the click handler: Firefox requires a user gesture.
  document.getElementById("grant").addEventListener("click", () => {
    api.permissions.request({ origins }).then(show, () => show(false));
  });

  api.permissions.contains({ origins }).then(show, () => show(false));
  api.permissions.onAdded?.addListener(() => api.permissions.contains({ origins }).then(show));
})();
