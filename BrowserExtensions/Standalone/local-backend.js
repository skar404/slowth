(function () {
  // Browsers without a Slowth host app (Chrome, Firefox) serve the native message
  // contract (Extension/NativeExtensionMessageHandler.swift + Shared/SharedStore.swift)
  // from storage.local instead. The shared WebExt scripts keep calling
  // runtime.sendNativeMessage and never know the difference. Never report
  // webAppHost here: background.js would then try connectNative.
  const ns = (globalThis.Unscroll = globalThis.Unscroll || {});
  const api = globalThis.chrome || globalThis.browser;

  const STORE_KEY = "slowthStore";
  const STRICT_DURATION_MS = 24 * 3600 * 1000;
  const STRICT_CANCEL_WINDOW_MS = 60 * 1000;
  const FEED_REMINDER_DAYS = 7;

  const backend = { now: () => Date.now() };

  function readStore() {
    return new Promise((resolve) => {
      try {
        api.storage.local.get([STORE_KEY], (items) => {
          void api.runtime.lastError;
          const value = items && items[STORE_KEY];
          resolve(value && typeof value === "object" ? value : {});
        });
      } catch (_) {
        resolve({});
      }
    });
  }

  function writeStore(store) {
    return new Promise((resolve, reject) => {
      try {
        api.storage.local.set({ [STORE_KEY]: store }, () => {
          const error = api.runtime.lastError;
          error ? reject(error) : resolve();
        });
      } catch (e) {
        reject(e);
      }
    });
  }

  function strictActive(store, now) {
    return (store.strictModeUntil || 0) * 1000 > now;
  }

  function canCancelStrict(store, now) {
    const until = (store.strictModeUntil || 0) * 1000;
    const start = (store.strictModeStartedAt || 0) * 1000;
    return until > now && start > 0 && start <= now && now < start + STRICT_CANCEL_WINDOW_MS;
  }

  function toggles(store) {
    return Object.fromEntries(ns.SITES.map(site =>
      [site, ns.normalizeSiteSettings(site, store.toggles && store.toggles[site])]));
  }

  function stateDict(store) {
    const state = {
      toggles: toggles(store),
      settingsVersion: 4,
      strictModeUntil: store.strictModeUntil || 0,
      strictModeStartedAt: store.strictModeStartedAt || 0,
      onboardingDone: !!store.onboardingDone,
      rulesFetchedAt: store.rulesFetchedAt || 0
    };
    if (typeof store.rules === "string") state.rules = store.rules;
    if (typeof store.rulesEtag === "string" && store.rulesEtag) state.rulesEtag = store.rulesEtag;
    return state;
  }

  function calendarDaysBetween(fromMs, toMs) {
    const a = new Date(fromMs); a.setHours(0, 0, 0, 0);
    const b = new Date(toMs); b.setHours(0, 0, 0, 0);
    return Math.round((b - a) / 86400000);
  }

  // Returns [response, storeToSave | null].
  function apply(store, payload, now) {
    const action = (payload && payload.action) || "";
    switch (action) {
      case "getState":
        return [{ ok: true, state: stateDict(store) }, null];

      case "setToggle": {
        const { site, feature, enabled } = payload;
        if (typeof site !== "string" || typeof feature !== "string" || typeof enabled !== "boolean" ||
            !Object.prototype.hasOwnProperty.call(ns.SITE_FEATURES, site) ||
            !ns.SITE_FEATURES[site].includes(feature)) {
          return [{ ok: false, reason: "invalid_args" }, null];
        }
        // Strict mode permits strengthening a policy, never weakening it or
        // enabling whole-site blocking.
        if (strictActive(store, now) && (!enabled || feature === "all")) {
          return [{ ok: false, reason: "strict", state: stateDict(store) }, null];
        }
        const all = toggles(store);
        all[site] = { ...all[site], [feature]: enabled };
        const next = { ...store, toggles: all };
        return [{ ok: true, state: stateDict(next) }, next];
      }

      case "setStrictMode": {
        if (typeof payload.enabled !== "boolean") return [{ ok: false, reason: "invalid_args" }, null];
        const active = strictActive(store, now);
        // Repeated enable requests must not renew the lock or its grace period.
        if (active && payload.enabled) return [{ ok: true, state: stateDict(store) }, null];
        if (active && !payload.enabled && !canCancelStrict(store, now)) {
          return [{ ok: false, reason: "strict", state: stateDict(store) }, null];
        }
        const next = { ...store };
        if (payload.enabled) {
          next.strictModeStartedAt = now / 1000;
          next.strictModeUntil = (now + STRICT_DURATION_MS) / 1000;
        } else {
          delete next.strictModeStartedAt;
          delete next.strictModeUntil;
        }
        return [{ ok: true, state: stateDict(next) }, next];
      }

      case "saveRules": {
        if (typeof payload.rules !== "string") return [{ ok: false, reason: "invalid_args" }, null];
        if (strictActive(store, now)) return [{ ok: false, reason: "strict" }, null];
        const next = { ...store, rules: payload.rules, rulesFetchedAt: now / 1000 };
        if (typeof payload.etag === "string" && payload.etag) next.rulesEtag = payload.etag;
        return [{ ok: true, state: stateDict(next) }, next];
      }

      case "rulesAttempt":
        return [{ ok: true }, { ...store, rulesLastAttemptAt: now / 1000 }];

      case "setOnboardingDone": {
        const value = typeof payload.value === "boolean" ? payload.value : true;
        if (!!store.onboardingDone === value) return [{ ok: true }, null];
        return [{ ok: true }, { ...store, onboardingDone: value }];
      }

      case "claimFeedReminder": {
        const last = store.lastFeedReminder;
        if (typeof last === "number" && calendarDaysBetween(last, now) < FEED_REMINDER_DAYS) {
          return [{ show: false }, null];
        }
        return [{ show: true }, { ...store, lastFeedReminder: now }];
      }

      case "recordInsights":
        // Insights are not offered in Chrome: counters are dropped.
        return [{ ok: true }, null];

      default:
        return [{ ok: false, reason: "unknown_action" }, null];
    }
  }

  // Serialize read-modify-write so concurrent RPCs never overwrite each other.
  let queue = Promise.resolve();
  backend.handle = function (payload) {
    const run = queue.then(async () => {
      const store = await readStore();
      const [response, next] = apply(store, payload || {}, backend.now());
      if (next) await writeStore(next);
      return response;
    });
    queue = run.catch(() => {});
    return run.catch(() => ({ ok: false, reason: "unknown" }));
  };

  ns.nativeBackend = backend;

  const sendNativeMessage = function (_application, payload, callback) {
    const result = backend.handle(payload);
    if (typeof callback === "function") {
      result.then(callback);
      return undefined;
    }
    return result;
  };
  // Shared code picks `browser` when it exists (Firefox, Safari) and `chrome`
  // otherwise, so install on every namespace present.
  for (const namespace of new Set([globalThis.chrome, globalThis.browser])) {
    const runtime = namespace && namespace.runtime;
    if (!runtime) continue;
    try { runtime.sendNativeMessage = sendNativeMessage; } catch (_) {}
    if (runtime.sendNativeMessage !== sendNativeMessage) {
      Object.defineProperty(runtime, "sendNativeMessage", { value: sendNativeMessage, configurable: true, writable: true });
    }
  }
})();
