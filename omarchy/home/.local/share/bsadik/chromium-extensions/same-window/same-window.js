// Keep web app navigation in one window: links with target="_blank" (or any
// other named target) and plain window.open(url) calls load in the current
// window. Popups opened with a features string, such as "Sign in with Google",
// still open as popups, because the page waits for them to report back.
(() => {
  if (window.top !== window) return;

  // popMagic (ExoClick / magsrv) is a pop-under ad script that sites paste
  // into their own page, so ad blockers can't stop it loading. On a click it
  // opens the link in a new tab and sends this window to an ad. Claim the
  // name first with a setter that ignores the site's `var popMagic = {...}`,
  // so popMagic.init() and the rest call into a stub that does nothing.
  const inert = new Proxy(function () {}, {
    get: (_, key) => (key === "then" || typeof key === "symbol" ? undefined : inert),
    set: () => true,
    apply: () => undefined,
  });
  try {
    Object.defineProperty(window, "popMagic", { get: () => inert, set() {}, configurable: false });
  } catch {}

  const opensElsewhere = (target) => {
    const t = (target || "").toLowerCase();
    return t !== "" && t !== "_self" && t !== "_top" && t !== "_parent";
  };

  const webUrl = (url) => {
    try {
      const u = new URL(url, location.href);
      return /^https?:$/.test(u.protocol) ? u.href : null;
    } catch {
      return null;
    }
  };

  // Sites that hide a pop-under inside their own code, where the stub above
  // can't reach it (Erome runs popMagic in a closure once it detects an ad
  // blocker). Its listeners sit on window in the capture phase; this script
  // runs before the page, so ours are registered first and fire first. Link
  // presses are hidden from every page script, and a plain left click on a
  // link is followed here, in this window.
  const guardedSites = ["erome.com"];
  const host = location.hostname;
  if (guardedSites.some((site) => host === site || host.endsWith("." + site))) {
    const realLink = (e) => {
      const link = e.composedPath().find((el) => el instanceof HTMLAnchorElement && el.href);
      if (!link || link.hasAttribute("download")) return null;
      const url = webUrl(link.href);
      if (!url) return null;
      // Leave "#" links alone: those are buttons the site's own scripts run,
      // such as the search icon (href="#", opens a modal). A bare "#" gives
      // an empty URL.hash, so test the raw attribute rather than the hash.
      if ((link.getAttribute("href") || "").trim().startsWith("#")) return null;
      const here = new URL(location.href), there = new URL(url);
      if (there.hash && there.origin + there.pathname + there.search === here.origin + here.pathname + here.search) return null;
      return url;
    };
    const guard = (e) => {
      if (!e.isTrusted) return;
      const url = realLink(e);
      if (!url) return;
      e.stopImmediatePropagation();
      if (e.type === "click" && e.button === 0 && !(e.ctrlKey || e.metaKey || e.shiftKey || e.altKey)) {
        e.preventDefault();
        location.assign(url);
      }
    };
    for (const type of ["pointerdown", "pointerup", "mousedown", "mouseup", "touchstart", "touchend", "click", "auxclick"]) {
      window.addEventListener(type, guard, true);
    }
  }

  // Erome's "I am 18 or older - enter" screen comes back in every private
  // window, since the answer lives in a cookie. Answer it the way the button
  // does (POST /user/disclaimer) and take the overlay away. Not by clicking the
  // button: without an ad blocker that click also opens an ad.
  if (host === "erome.com" || host.endsWith(".erome.com")) {
    document.addEventListener("DOMContentLoaded", () => {
      const disclaimer = document.getElementById("disclaimer");
      if (!disclaimer) return;
      fetch("/user/disclaimer", { method: "POST", credentials: "same-origin", headers: { "X-Requested-With": "XMLHttpRequest" } }).catch(() => {});
      disclaimer.remove();
      document.body.style.overflow = "visible";
    });
  }

  // Registered on window during bubbling, so the page's own handlers run first
  // and a link the page already handled (defaultPrevented) is left alone.
  window.addEventListener("click", (e) => {
    if (e.defaultPrevented || e.button !== 0) return;
    if (e.ctrlKey || e.metaKey || e.shiftKey || e.altKey) return;
    const link = e.composedPath().find((el) => el instanceof HTMLAnchorElement && el.href);
    if (!link || link.hasAttribute("download") || !opensElsewhere(link.target)) return;
    const url = webUrl(link.href);
    if (!url) return;
    e.preventDefault();
    location.assign(url);
  });

  const open = window.open;
  window.open = function (url, target, features) {
    const href = url ? webUrl(String(url)) : null;
    if (!href || features || (target && !opensElsewhere(target))) {
      return open.apply(this, arguments);
    }
    location.assign(href);
    return window;
  };
})();
