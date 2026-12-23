// Videonun üstüne gelince "Ayrı pencerede oynat" düğmesi gösterir. Tıklanınca oynatıcı sayfanın
// tam ekranına alınır; Gezer bu isteği tam ekran yerine küçük, bağımsız bir pencerede karşılar.
(() => {
    if (window.__gezerPopout) return;
    window.__gezerPopout = true;
    const minWidth = 240, minHeight = 135;
    let host = null, button = null, current = null, hideTimer = 0;

    const area = video => {
        const r = video.getBoundingClientRect();
        return r.width >= minWidth && r.height >= minHeight && r.bottom > 0 && r.right > 0 &&
               r.top < innerHeight && r.left < innerWidth ? r.width * r.height : 0;
    };
    const playable = video => video.readyState > 0 || video.currentSrc || video.srcObject;
    const pick = () => [...document.querySelectorAll("video")]
        .filter(v => playable(v) && area(v))
        .sort((a, b) => (a.paused - b.paused) || area(b) - area(a))[0] || null;
    // YouTube tam ekrana geçerken oynatıcısını sayfada başka yere taşır; öğeyi biz tam ekran yaparsak
    // taşınınca tam ekrandan düşer. Bu yüzden orada sitenin kendi tam ekran düğmesi kullanılır.
    function enlarge(video) {
        const own = video.closest(".html5-video-player")?.querySelector(".ytp-fullscreen-button");
        if (own && !own.disabled && own.getAttribute("aria-disabled") !== "true") own.click();
        else video.requestFullscreen().catch(() => {});
    }

    function open(video) {
        if (!video || document.fullscreenElement || !document.fullscreenEnabled) return false;
        const ratio = video.videoWidth && video.videoHeight ? video.videoWidth / video.videoHeight : 16 / 9;
        console.info("__GEZER_POPOUT__:" + JSON.stringify({ ratio }));
        hide();
        setTimeout(() => enlarge(video), 60);
        return true;
    }

    function build() {
        host = document.createElement("div");
        const css = host.style;
        css.setProperty("all", "initial", "important");
        for (const [k, v] of [["position", "fixed"], ["z-index", "2147483647"], ["display", "none"]])
            css.setProperty(k, v, "important");
        const root = host.attachShadow({ mode: "closed" });
        button = document.createElement("button");
        button.type = "button";
        button.textContent = "Ayrı pencerede oynat";
        Object.assign(button.style, {
            font: "600 13px system-ui, sans-serif", color: "#fff", background: "rgba(20,22,28,.86)",
            border: "1px solid rgba(255,255,255,.28)", borderRadius: "999px", padding: "7px 14px",
            cursor: "pointer", whiteSpace: "nowrap", boxShadow: "0 2px 10px rgba(0,0,0,.35)"
        });
        for (const type of ["pointerdown", "mousedown", "pointerup", "mouseup", "dblclick"])
            button.addEventListener(type, e => e.stopPropagation());
        button.addEventListener("click", e => {
            e.preventDefault();
            e.stopPropagation();
            if (e.isTrusted) open(current);
        });
        root.append(button);
    }
    function hide() {
        clearTimeout(hideTimer);
        if (host) host.style.setProperty("display", "none", "important");
        current = null;
    }
    function show(video) {
        if (!host) build();
        if (!host.isConnected) document.documentElement.append(host);
        const r = video.getBoundingClientRect();
        current = video;
        host.style.setProperty("display", "block", "important");
        const left = Math.max(0, r.left) + (Math.min(innerWidth, r.right) - Math.max(0, r.left)) / 2;
        host.style.setProperty("left", left - host.offsetWidth / 2 + "px", "important");
        host.style.setProperty("top", Math.max(0, r.top) + 12 + "px", "important");
        clearTimeout(hideTimer);
        hideTimer = setTimeout(hide, 2500);
    }

    let last = 0;
    addEventListener("mousemove", e => {
        if (e.timeStamp - last < 80) return;
        last = e.timeStamp;
        if (host && e.composedPath().includes(host)) {
            clearTimeout(hideTimer);
            hideTimer = setTimeout(hide, 2500);
            return;
        }
        if (document.fullscreenElement) return hide();
        const under = [...document.querySelectorAll("video")].find(v => {
            const r = v.getBoundingClientRect();
            return playable(v) && area(v) && e.clientX >= r.left && e.clientX <= r.right &&
                   e.clientY >= r.top && e.clientY <= r.bottom;
        });
        if (under) show(under); else if (current) hide();
    }, { capture: true, passive: true });
    addEventListener("scroll", () => { if (current) hide(); }, { capture: true, passive: true });
    document.addEventListener("fullscreenchange", hide, true);

    // Menü ve kısayol: Gezer yalnız bu iş için F24 gönderir.
    addEventListener("keydown", e => {
        if (e.keyCode !== 135 || !e.isTrusted) return;
        e.preventDefault();
        e.stopImmediatePropagation();
        open(pick());
    }, true);
})();
