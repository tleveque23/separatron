// Separatron's site: the language switch, and the download links of the latest releases.
(function () {
  "use strict";
  var root = document.documentElement;

  // Language: EN / FR buttons, saved for the next visit, and in the address (?lang=fr) to share it.
  function setLang(lang, save) {
    root.lang = lang;
    root.dataset.lang = lang;
    document.title = lang === "fr"
      ? "Separatron : séparez un morceau en pistes, sur votre ordinateur"
      : "Separatron: split a song into tracks, on your computer";
    document.querySelectorAll("[data-set-lang]").forEach(function (b) {
      b.setAttribute("aria-pressed", b.dataset.setLang === lang ? "true" : "false");
    });
    if (save) {
      try { localStorage.setItem("separatron.lang", lang); } catch (e) {}
      var url = new URL(location.href);
      url.searchParams.set("lang", lang);
      if (url.hash === "#fr" || url.hash === "#en") url.hash = "";
      history.replaceState(null, "", url);
    }
    showHeroTarget();
  }
  document.querySelectorAll("[data-set-lang]").forEach(function (b) {
    b.addEventListener("click", function () { setLang(b.dataset.setLang, true); });
  });

  // The GitHub menu closes on a click elsewhere.
  document.addEventListener("click", function (e) {
    document.querySelectorAll("details.ghmenu[open]").forEach(function (d) {
      if (!d.contains(e.target)) d.removeAttribute("open");
    });
  });

  // The visitor's system, to put its download first.
  var ua = navigator.userAgent;
  var os = /Windows/i.test(ua) ? "windows"
    : /Macintosh|Mac OS X/i.test(ua) && !/iPhone|iPad/i.test(ua) ? "mac"
    : /Linux|X11|CrOS/i.test(ua) && !/Android/i.test(ua) ? "linux"
    : null;
  var osName = { mac: "macOS", windows: "Windows", linux: "Linux" };
  var heroAsset = { mac: "mac-dmg", windows: "win-setup" };
  if (os) {
    var card = document.getElementById("dl-" + os);
    if (card) card.classList.add("current");
  }
  function showHeroTarget() {
    var small = document.getElementById("hero-for");
    if (!small) return;
    if (!os) { small.textContent = ""; return; }
    small.textContent = (root.dataset.lang === "fr" ? "pour " : "for ") + osName[os];
  }

  // Download links: the files of each repository's latest release, found by their names.
  var patterns = {
    "mac-dmg": /\.dmg$/,
    "mac-zip": /-macos-arm64\.zip$/,
    "win-setup": /-windows-x64-setup\.exe$/,
    "win-zip": /-windows-x64\.zip$/,
    "deb-amd64": /_amd64\.deb$/,
    "deb-arm64": /_arm64\.deb$/,
    "rpm-x86_64": /\.x86_64\.rpm$/,
    "rpm-aarch64": /\.aarch64\.rpm$/,
    "appimage-x86_64": /-x86_64\.AppImage$/,
    "appimage-aarch64": /-aarch64\.AppImage$/
  };
  function apply(release, kind) {
    var assets = release.assets || [];
    Object.keys(patterns).forEach(function (key) {
      var asset = assets.filter(function (a) { return patterns[key].test(a.name); })[0];
      if (!asset) return;
      document.querySelectorAll('[data-asset="' + key + '"]').forEach(function (link) {
        link.href = asset.browser_download_url;
      });
    });
    var v = (release.tag_name || "").replace(/^v/, "");
    if (v) {
      document.querySelectorAll('[data-version="' + kind + '"]').forEach(function (p) {
        p.textContent = "Version " + v;
      });
    }
  }
  function latest(repo, kind) {
    return fetch("https://api.github.com/repos/tleveque23/" + repo + "/releases/latest", {
      headers: { Accept: "application/vnd.github+json" }
    }).then(function (r) { return r.ok ? r.json() : null; })
      .then(function (release) { if (release) apply(release, kind); })
      .catch(function () { /* the links stay on the releases page */ });
  }
  Promise.all([latest("separatron", "mac"), latest("separatronRust", "rust")]).then(function () {
    // The hero button downloads the file for this system; on Linux it goes to the choices.
    var hero = document.getElementById("hero-download");
    var key = heroAsset[os];
    if (!hero || !key) return;
    var link = document.querySelector('[data-asset="' + key + '"]');
    if (link && /\/download\//.test(link.href)) hero.href = link.href;
  });

  setLang(root.dataset.lang || "en", false);
})();
