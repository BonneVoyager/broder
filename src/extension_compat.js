// Chromium extension APIs that the system WebKit does not provide. Broder runs
// this before an extension's own code, in its service worker and in its pages.
// It only adds what is missing, so a WebKit that gains one of these APIs wins.
(() => {
  "use strict";
  const api = globalThis.browser ?? globalThis.chrome;
  const runtime = api?.runtime;
  // Content scripts never load this; a page without the extension API has nothing to extend.
  if (!runtime || typeof runtime.getManifest !== "function") return;

  const define = (object, name, make) => {
    if (object[name] !== undefined) return;
    try { object[name] = make(); } catch {}
  };
  // An event Broder has no source for: it accepts listeners and never fires.
  const silentEvent = () => {
    const listeners = new Set();
    return {
      addListener: listener => void listeners.add(listener),
      removeListener: listener => void listeners.delete(listener),
      hasListener: listener => listeners.has(listener),
      hasListeners: () => listeners.size > 0,
    };
  };

  define(runtime, "OnInstalledReason", () => ({ CHROME_UPDATE: "chrome_update", INSTALL: "install", SHARED_MODULE_UPDATE: "shared_module_update", UPDATE: "update" }));
  define(runtime, "OnRestartRequiredReason", () => ({ APP_UPDATE: "app_update", OS_UPDATE: "os_update", PERIODIC: "periodic" }));
  define(runtime, "PlatformOs", () => ({ ANDROID: "android", CROS: "cros", FUCHSIA: "fuchsia", LINUX: "linux", MAC: "mac", OPENBSD: "openbsd", WIN: "win" }));
  define(runtime, "PlatformArch", () => ({ ARM: "arm", ARM64: "arm64", MIPS: "mips", MIPS64: "mips64", X86_32: "x86-32", X86_64: "x86-64" }));
  define(runtime, "RequestUpdateCheckStatus", () => ({ NO_UPDATE: "no_update", THROTTLED: "throttled", UPDATE_AVAILABLE: "update_available" }));
  define(runtime, "ContextType", () => ({ BACKGROUND: "BACKGROUND", DEVELOPER_TOOLS: "DEVELOPER_TOOLS", OFFSCREEN_DOCUMENT: "OFFSCREEN_DOCUMENT", POPUP: "POPUP", SIDE_PANEL: "SIDE_PANEL", TAB: "TAB" }));
  // Broder does not update extensions by itself, so neither event has a cause.
  define(runtime, "onUpdateAvailable", silentEvent);
  define(runtime, "onRestartRequired", silentEvent);

  // Everything below asks Broder itself, over the native-message channel it
  // reserves for this script. Other host names are answered as "not found".
  const send = typeof runtime.sendNativeMessage === "function" ? runtime.sendNativeMessage.bind(runtime) : null;
  if (!send) return;
  const host = "org.libred.broder.extensions";
  const requested = new Set(runtime.getManifest().permissions ?? []);
  // Chrome reports a failure to a callback through runtime.lastError, which only
  // WebKit can set. It is set while WebKit runs the callback of a failed native
  // message, so the caller's callback has to run inside that one.
  const ask = (method, parameters, callback, result = reply => reply) => {
    if (typeof callback === "function") {
      send(host, { method, parameters }, reply => (runtime.lastError ? callback() : callback(result(reply))));
      return undefined;
    }
    return new Promise((resolve, reject) => {
      send(host, { method, parameters }, reply => {
        const failure = runtime.lastError;
        if (failure) reject(new Error(String(failure.message).replace(/^Invalid call to runtime\.sendNativeMessage\(\)\. /, "")));
        else resolve(result(reply));
      });
    });
  };
  const nothing = () => undefined;

  if (requested.has("identity")) {
    define(api, "identity", () => ({
      getRedirectURL: (path = "") => `https://${runtime.id}.chromiumapp.org/${String(path).replace(/^\/+/, "")}`,
      launchWebAuthFlow: (details, callback) => ask("identity.launchWebAuthFlow", { url: String(details?.url ?? ""), interactive: details?.interactive === true }, callback, reply => reply.url),
    }));
  }

  if (requested.has("offscreen")) {
    const document = callback => ask("offscreen.document", {}, callback);
    define(api, "offscreen", () => ({
      Reason: Object.fromEntries(["TESTING", "AUDIO_PLAYBACK", "IFRAME_SCRIPTING", "DOM_SCRAPING", "BLOBS", "DOM_PARSER", "USER_MEDIA", "DISPLAY_MEDIA", "WEB_RTC", "CLIPBOARD", "LOCAL_STORAGE", "WORKERS", "BATTERY_STATUS", "MATCH_MEDIA", "GEOLOCATION"].map(reason => [reason, reason])),
      createDocument: (parameters, callback) => ask("offscreen.createDocument", { url: String(parameters?.url ?? "") }, callback, nothing),
      closeDocument: callback => ask("offscreen.closeDocument", {}, callback, nothing),
      hasDocument: callback => ask("offscreen.document", {}, callback, reply => typeof reply.url === "string"),
    }));
    // Broder only keeps track of the offscreen document, so that is the one
    // kind of context this can report; popups and tabs are never listed.
    define(runtime, "getContexts", () => (filter, callback) => {
      const fields = { contextTypes: "contextType", contextIds: "contextId", documentIds: "documentId", documentOrigins: "documentOrigin", documentUrls: "documentUrl", frameIds: "frameId", tabIds: "tabId", windowIds: "windowId" };
      // Chromium compares addresses, so "/page.html" names the extension's own page.
      const address = value => { try { return new URL(value, runtime.getURL("")).href; } catch { return value; } };
      const matching = reply => {
        if (typeof reply.url !== "string" || filter?.incognito === true) return [];
        const context = { contextType: "OFFSCREEN_DOCUMENT", contextId: reply.identifier, documentId: reply.identifier, documentOrigin: new URL(reply.url).origin, documentUrl: reply.url, frameId: -1, incognito: false, tabId: -1, windowId: -1 };
        const wanted = Object.entries(fields).every(([list, field]) => {
          if (!Array.isArray(filter?.[list])) return true;
          return (list === "documentUrls" ? filter[list].map(address) : filter[list]).includes(context[field]);
        });
        return wanted ? [context] : [];
      };
      if (typeof callback === "function") return void document(reply => (runtime.lastError ? callback() : callback(matching(reply))));
      return document().then(matching);
    });
  }

  if (requested.has("idle")) {
    define(api, "idle", () => ({
      IdleState: { ACTIVE: "active", IDLE: "idle", LOCKED: "locked" },
      queryState: (seconds, callback) => ask("idle.queryState", { seconds: Number(seconds) || 0 }, callback, reply => reply.state),
      // Broder answers when asked and does not watch for the change.
      setDetectionInterval: nothing,
      onStateChanged: silentEvent(),
    }));
  }

  if (requested.has("system.display")) {
    define(api, "system", () => ({}));
    if (api.system) define(api.system, "display", () => ({
      getInfo: (flags, callback) => ask("system.display.getInfo", {}, typeof flags === "function" ? flags : callback, reply => reply.displays),
      onDisplayChanged: silentEvent(),
    }));
  }

  if (requested.has("notifications")) {
    let created = 0;
    define(api, "notifications", () => ({
      TemplateType: { BASIC: "basic", IMAGE: "image", LIST: "list", PROGRESS: "progress" },
      PermissionLevel: { GRANTED: "granted", DENIED: "denied" },
      create: (...values) => {
        const callback = typeof values.at(-1) === "function" ? values.pop() : undefined;
        const options = values.pop() ?? {};
        const identifier = typeof values[0] === "string" && values[0] ? values[0] : `${runtime.id}-${Date.now()}-${++created}`;
        return ask("notifications.create", { identifier, title: String(options.title ?? ""), message: String(options.message ?? "") }, callback, () => identifier);
      },
      update: (identifier, options, callback) => ask("notifications.create", { identifier: String(identifier), title: String(options?.title ?? ""), message: String(options?.message ?? "") }, callback, () => true),
      clear: (identifier, callback) => ask("notifications.clear", { identifier: String(identifier) }, callback, reply => reply.cleared === true),
      getAll: callback => ask("notifications.getAll", {}, callback, reply => Object.fromEntries(reply.identifiers.map(identifier => [identifier, true]))),
      getPermissionLevel: callback => ask("notifications.getPermissionLevel", {}, callback, reply => reply.level),
      // Broder shows the notification and does not report what the user does with it.
      onClicked: silentEvent(),
      onButtonClicked: silentEvent(),
      onClosed: silentEvent(),
      onPermissionLevelChanged: silentEvent(),
    }));
  }
})();
