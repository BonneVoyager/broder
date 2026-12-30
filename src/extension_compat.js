// Chromium extension APIs that the system WebKit does not provide. Origami runs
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
  // An event fires through the listeners it is made with.
  const event = listeners => ({
    addListener: listener => void listeners.add(listener),
    removeListener: listener => void listeners.delete(listener),
    hasListener: listener => listeners.has(listener),
    hasListeners: () => listeners.size > 0,
  });
  // An event Origami has no source for: it accepts listeners and never fires.
  const silentEvent = () => event(new Set());

  define(runtime, "OnInstalledReason", () => ({ CHROME_UPDATE: "chrome_update", INSTALL: "install", SHARED_MODULE_UPDATE: "shared_module_update", UPDATE: "update" }));
  define(runtime, "OnRestartRequiredReason", () => ({ APP_UPDATE: "app_update", OS_UPDATE: "os_update", PERIODIC: "periodic" }));
  define(runtime, "PlatformOs", () => ({ ANDROID: "android", CROS: "cros", FUCHSIA: "fuchsia", LINUX: "linux", MAC: "mac", OPENBSD: "openbsd", WIN: "win" }));
  define(runtime, "PlatformArch", () => ({ ARM: "arm", ARM64: "arm64", MIPS: "mips", MIPS64: "mips64", X86_32: "x86-32", X86_64: "x86-64" }));
  define(runtime, "RequestUpdateCheckStatus", () => ({ NO_UPDATE: "no_update", THROTTLED: "throttled", UPDATE_AVAILABLE: "update_available" }));
  define(runtime, "ContextType", () => ({ BACKGROUND: "BACKGROUND", DEVELOPER_TOOLS: "DEVELOPER_TOOLS", OFFSCREEN_DOCUMENT: "OFFSCREEN_DOCUMENT", POPUP: "POPUP", SIDE_PANEL: "SIDE_PANEL", TAB: "TAB" }));
  // Origami does not update extensions by itself, so neither event has a cause.
  define(runtime, "onUpdateAvailable", silentEvent);
  define(runtime, "onRestartRequired", silentEvent);

  // Everything below asks Origami itself, over the native-message channel it
  // reserves for this script. Other host names are answered as "not found".
  const send = typeof runtime.sendNativeMessage === "function" ? runtime.sendNativeMessage.bind(runtime) : null;
  if (!send) return;
  const host = "org.libred.origami.extensions";
  // The same channel, kept open. Origami answers it only to carry a captured tab.
  const connect = typeof runtime.connectNative === "function" ? runtime.connectNative.bind(runtime) : null;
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
    // Origami only keeps track of the offscreen document, so that is the one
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

  if (requested.has("tabCapture")) {
    // WebKit numbers tabs itself and cannot tell Origami which of its tabs a
    // number means. Asking WebKit for a tab's zoom makes it call Origami's object
    // for that tab, so a zoom request between two messages shows Origami the tab.
    // Another zoom request can land in between; Origami then names no tab.
    const locate = async tabId => {
      if (typeof tabId !== "number") return undefined;
      for (let attempt = 0; attempt < 3; attempt++) {
        await ask("tabCapture.mark", {});
        try { await api.tabs.getZoom(tabId); } catch { return undefined; }
        const reply = await ask("tabCapture.tab", {});
        if (typeof reply.tab === "string") return reply.tab;
      }
      return undefined;
    };
    const watchers = new Set();
    const tabCapture = {
      TabCaptureState: { PENDING: "pending", ACTIVE: "active", STOPPED: "stopped", ERROR: "error" },
      getMediaStreamId: (...values) => {
        const callback = typeof values.at(-1) === "function" ? values.pop() : undefined;
        const options = values[0] ?? {};
        // Origami words every refusal, so one that is found here is only passed on.
        const found = (async () => {
          const target = options.targetTabId ?? (await api.tabs.query({ active: true, lastFocusedWindow: true }))[0]?.id;
          const parameters = { tab: await locate(target), number: target };
          if (options.consumerTabId !== undefined && options.consumerTabId !== null) parameters.consumer = await api.tabs.get(options.consumerTabId).then(() => "tab", () => "missing");
          return parameters;
        })().catch(() => ({}));
        const answered = found.then(parameters => ask("tabCapture.getMediaStreamId", parameters, callback, reply => reply.streamId));
        return callback ? undefined : answered;
      },
      getCapturedTabs: callback => ask("tabCapture.getCapturedTabs", {}, callback, reply => reply.tabs),
      // Origami reaches only the page that holds a captured stream, so this
      // fires in that page and in none of the extension's other contexts.
      onStatusChanged: event(watchers),
    };
    define(api, "tabCapture", () => tabCapture);
    const devices = globalThis.navigator?.mediaDevices;
    if (connect && api.tabCapture === tabCapture && typeof devices?.getUserMedia === "function") {
      const limit = value => (typeof value === "number" || (typeof value === "string" && value.trim() !== "") ? Number(value) : undefined);
      // Origami pictures the tab and sends each picture as a JPEG. This page
      // draws it on a canvas, whose stream is the video track, and then says
      // so. Origami sends the next picture only after that, so a busy page gets
      // fewer frames and never a backlog of them. Sound comes as samples, which
      // this page plays into the audio track.
      const open = (streamId, limits, audible) => new Promise((resolve, reject) => {
        const port = connect(host);
        // Every track and clone of the capture, with its kind and native stop.
        const tracks = new Map();
        let tab, live, draw, hear, sound;
        const report = status => { for (const watcher of watchers) try { watcher({ tabId: tab, status, fullscreen: false }); } catch {} };
        const end = () => {
          if (!live) return;
          live = false;
          draw = null;
          hear = null;
          sound?.close().catch(() => {});
          sound = null;
          report("stopped");
        };
        const own = (track, kind) => {
          const halt = track.stop.bind(track);
          const clone = track.clone.bind(track);
          tracks.set(track, { halt, kind });
          track.clone = () => own(clone(), kind);
          // The capture lasts until the page has stopped every track of it.
          track.stop = () => {
            halt();
            if (!live) return;
            let kindLive = false, anyLive = false;
            for (const [other, info] of tracks) if (other.readyState !== "ended") {
              anyLive = true;
              if (info.kind === kind) kindLive = true;
            }
            if (!anyLive) {
              end();
              port.disconnect();
            } else if (!kindLive) {
              if (kind === "video") draw = null;
              else { hear = null; sound?.close().catch(() => {}); sound = null; }
              try { port.postMessage({ stop: kind }); } catch {}
            }
          };
          return track;
        };
        const pushFrame = () => {
          for (const [other, info] of tracks) if (info.kind === "video" && other.readyState !== "ended" && typeof other.requestFrame === "function") {
            other.requestFrame();
            return;
          }
        };
        port.onDisconnect.addListener(() => {
          // Read so that WebKit does not log it as an unchecked error.
          void runtime.lastError;
          if (!tracks.size) return void reject(new DOMException("Error starting tab capture", "AbortError"));
          if (!live) return;
          // A track that ends by itself says so; one that its page stops does not.
          for (const [track, { halt }] of tracks) if (track.readyState !== "ended") {
            halt();
            track.dispatchEvent(new Event("ended"));
          }
          end();
        });
        port.onMessage.addListener(async message => {
          if (message.opened && !tracks.size) {
            tab = message.opened.tab;
            const stream = new MediaStream();
            if (message.opened.width) {
              const canvas = document.createElement("canvas");
              const context = canvas.getContext("2d", { alpha: false });
              canvas.width = message.opened.width;
              canvas.height = message.opened.height;
              context.fillRect(0, 0, canvas.width, canvas.height);
              const track = own(canvas.captureStream(0).getVideoTracks()[0], "video");
              // The stream starts on a black frame, so that it never waits for the tab.
              track.requestFrame();
              stream.addTrack(track);
              draw = async frame => {
                const picture = await createImageBitmap(new Blob([Uint8Array.fromBase64(frame)], { type: "image/jpeg" }));
                try {
                  if (!draw) return;
                  // The track keeps its size, so a tab that changed shape is fitted inside it.
                  const scale = Math.min(canvas.width / picture.width, canvas.height / picture.height);
                  const width = picture.width * scale, height = picture.height * scale;
                  context.fillRect(0, 0, canvas.width, canvas.height);
                  context.drawImage(picture, (canvas.width - width) / 2, (canvas.height - height) / 2, width, height);
                } finally {
                  picture.close();
                }
                pushFrame();
              };
            }
            if (audible) {
              // Sound arrives in pieces a few hundredths of a second long. Each is
              // played into the track right where the one before it ends, on this
              // clock, which counts in samples so that no sample is lost or doubled
              // where two pieces meet.
              sound = new AudioContext();
              sound.resume().catch(() => {});
              const output = sound.createMediaStreamDestination();
              stream.addTrack(own(output.stream.getAudioTracks()[0], "audio"));
              const rate = sound.sampleRate, lead = Math.round(rate / 5);
              let next = 0, skipping = false;
              hear = piece => {
                // Sound that arrives before this clock runs would wait for it, and
                // then play late for as long as the capture lasts. A context says
                // that it runs a moment before its clock leaves zero, and sound
                // placed on a clock at zero gets no head start.
                if (sound.state !== "running" || !sound.currentTime) {
                  if (sound.state !== "closed") sound.resume().catch(() => {});
                  return;
                }
                if (!(piece.rate > 0)) return;
                const samples = new Float32Array(Uint8Array.fromBase64(piece.sound).buffer);
                const frames = Math.floor(samples.length / 2);
                if (!frames) return;
                const now = Math.ceil(sound.currentTime * rate);
                // Nothing is waiting to be played. Starting a fifth of a second ahead
                // leaves room for pieces that arrive late.
                if (next < now) next = now + lead;
                // More than a second is waiting, because this page was held up while
                // the tab went on. Sound is let go until the track is close to the tab again.
                skipping = next > now + lead && (skipping || next > now + rate);
                if (skipping) return;
                const buffer = sound.createBuffer(2, frames, piece.rate);
                for (let side = 0; side < 2; side++) {
                  const data = buffer.getChannelData(side);
                  for (let index = 0; index < frames; index++) data[index] = samples[2 * index + side];
                }
                const source = sound.createBufferSource();
                source.buffer = buffer;
                source.connect(output);
                source.onended = () => source.disconnect();
                source.start(next / rate);
                next += frames * rate / piece.rate;
              };
            }
            live = true;
            report("active");
            resolve(stream);
            return;
          }
          if (typeof message.frame === "string" && draw) {
            try { await draw(message.frame); } catch {}
            try { port.postMessage({ ack: true }); } catch {}
          }
          if (typeof message.sound === "string" && hear) {
            try { hear(message); } catch {}
            try { port.postMessage({ heard: true }); } catch {}
          }
        });
        port.postMessage({ open: streamId, video: limits && { maxWidth: limit(limits.maxWidth), maxHeight: limit(limits.maxHeight), maxFrameRate: limit(limits.maxFrameRate) }, audio: audible });
      });
      const camera = devices.getUserMedia.bind(devices);
      const tabSource = constraint => (constraint?.mandatory?.chromeMediaSource === "tab" ? constraint.mandatory : undefined);
      devices.getUserMedia = constraints => {
        const video = tabSource(constraints?.video), audio = tabSource(constraints?.audio);
        if (!video && !audio) return camera(constraints);
        if ((constraints?.video && !video) || (constraints?.audio && !audio) || (video && audio && video.chromeMediaSourceId !== audio.chromeMediaSourceId)) {
          return Promise.reject(new DOMException("Invalid state", "InvalidStateError"));
        }
        return open(String((video ?? audio).chromeMediaSourceId ?? ""), video, Boolean(audio));
      };
      tabCapture.capture = (options, callback) => {
        const done = stream => { if (typeof callback === "function") callback(stream); };
        const fail = message => send(host, { method: "tabCapture.fail", parameters: { message } }, () => done(null));
        if (!options?.audio && !options?.video) return void fail("Capture failed. No media types specified.");
        tabCapture.getMediaStreamId({}, id => {
          // This runs inside WebKit's own callback, where a refusal is still in runtime.lastError.
          if (runtime.lastError) return void done(null);
          const source = (wanted, given) => (wanted ? { mandatory: { ...given?.mandatory, chromeMediaSource: "tab", chromeMediaSourceId: id } } : false);
          devices.getUserMedia({ audio: source(options?.audio, options?.audioConstraints), video: source(options?.video, options?.videoConstraints) }).then(done, error => fail(error?.message));
        });
      };
    }
  }

  if (requested.has("idle")) {
    define(api, "idle", () => ({
      IdleState: { ACTIVE: "active", IDLE: "idle", LOCKED: "locked" },
      queryState: (seconds, callback) => ask("idle.queryState", { seconds: Number(seconds) || 0 }, callback, reply => reply.state),
      // Origami answers when asked and does not watch for the change.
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
      // Origami shows the notification and does not report what the user does with it.
      onClicked: silentEvent(),
      onButtonClicked: silentEvent(),
      onClosed: silentEvent(),
      onPermissionLevelChanged: silentEvent(),
    }));
  }
})();
