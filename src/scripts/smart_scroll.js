(() => {
    if (window.__gezerSmartScrollInstalled) return;
    window.__gezerSmartScrollInstalled = true;

    const DEADZONE = 10;
    const DRAG_THRESHOLD = 12;
    // Hız saniye başına piksel: ekranın yenileme hızından bağımsız (60/144 Hz aynı hissettirir).
    const MAX_SPEED = 7000;

    let active = false;
    let originX = 0;
    let originY = 0;
    let curX = 0;
    let curY = 0;
    let chain = [];
    let accX = 0;
    let accY = 0;
    let canScrollX = false;
    let canScrollY = false;
    let dragged = false;
    let rafId = 0;
    let indicator = null;
    let prevCursor = "";

    function isInteractive(el) {
        while (el && el !== document.body && el !== document.documentElement) {
            const tag = el.tagName;
            if (
                tag === "A" ||
                tag === "BUTTON" ||
                tag === "INPUT" ||
                tag === "TEXTAREA" ||
                tag === "SELECT" ||
                tag === "LABEL" ||
                tag === "VIDEO" ||
                tag === "AUDIO" ||
                el.isContentEditable ||
                el.getAttribute?.("role") === "link" ||
                el.getAttribute?.("role") === "button"
            ) {
                return true;
            }
            el = el.parentElement;
        }
        return false;
    }

    const root = () => document.scrollingElement || document.documentElement;

    function overflows(node, axis) {
        const style = window.getComputedStyle(node);
        const o = axis === "y" ? style.overflowY : style.overflowX;
        if (!(o === "auto" || o === "scroll" || o === "overlay")) return false;
        return axis === "y" ? node.scrollHeight > node.clientHeight + 1 : node.scrollWidth > node.clientWidth + 1;
    }

    // Tıklanan yerden köke kadar kaydırılabilir kutuların zinciri (Shadow DOM dahil), en sonda sayfanın kendisi.
    function scrollChain(start) {
        const chain = [];
        let node = start;
        while (node && node !== document.documentElement && node !== document.body) {
            if (node.nodeType === 1 && (overflows(node, "y") || overflows(node, "x"))) chain.push(node);
            node = node.parentElement || (node.getRootNode && node.getRootNode().host) || null;
        }
        const r = root();
        if (r.scrollHeight > window.innerHeight + 1 || r.scrollWidth > window.innerWidth + 1) chain.push(r);
        return chain;
    }

    function canMove(el, axis, dir) {
        const r = root();
        if (el === r) {
            const max = axis === "y" ? r.scrollHeight - window.innerHeight : r.scrollWidth - window.innerWidth;
            const pos = axis === "y" ? window.scrollY : window.scrollX;
            return dir < 0 ? pos > 0 : pos < max - 1;
        }
        if (!overflows(el, axis)) return false;
        const pos = axis === "y" ? el.scrollTop : el.scrollLeft;
        const max = axis === "y" ? el.scrollHeight - el.clientHeight : el.scrollWidth - el.clientWidth;
        return dir < 0 ? pos > 0 : pos < max - 1;
    }

    // Tekerlek gibi: kutu o yönde gidemiyorsa bir üsttekine geçer. Kaydırdığı piksel sayısını döndürür.
    function scrollAxis(axis, amount) {
        if (!amount) return 0;
        const dir = amount < 0 ? -1 : 1;
        for (const el of chain) {
            if (!canMove(el, axis, dir)) continue;
            const r = root();
            const before = el === r ? (axis === "y" ? window.scrollY : window.scrollX) : (axis === "y" ? el.scrollTop : el.scrollLeft);
            // "instant": sitenin scroll-behavior: smooth ayarı her adımı animasyona çevirip kaydırmayı süründürmesin.
            const opts = { left: axis === "x" ? amount : 0, top: axis === "y" ? amount : 0, behavior: "instant" };
            if (el === r) window.scrollBy(opts);
            else el.scrollBy(opts);
            const after = el === r ? (axis === "y" ? window.scrollY : window.scrollX) : (axis === "y" ? el.scrollTop : el.scrollLeft);
            if (after !== before) return after - before;
        }
        return 0;
    }

    function createIndicator(x, y, xOk, yOk) {
        const host = document.createElement("div");
        host.id = "__gezer_autoscroll_indicator";
        const dark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;
        Object.assign(host.style, {
            position: "fixed",
            left: `${x - 16}px`,
            top: `${y - 16}px`,
            width: "32px",
            height: "32px",
            borderRadius: "50%",
            zIndex: "2147483647",
            pointerEvents: "none",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            background: dark ? "rgba(24, 25, 29, 0.84)" : "rgba(255, 255, 255, 0.88)",
            border: dark ? "1.5px solid rgba(255, 255, 255, 0.28)" : "1.5px solid rgba(22, 25, 30, 0.22)",
            boxShadow: "0 4px 16px rgba(0, 0, 0, 0.24)",
            backdropFilter: "blur(8px)",
            transition: "transform 80ms ease-out",
        });

        const ns = "http://www.w3.org/2000/svg";
        const svg = document.createElementNS(ns, "svg");
        svg.setAttribute("width", "32");
        svg.setAttribute("height", "32");
        svg.setAttribute("viewBox", "0 0 32 32");

        function arrow(path) {
            const element = document.createElementNS(ns, "path");
            element.setAttribute("d", path);
            element.setAttribute("fill", dark ? "#f2f2f3" : "#16191e");
            svg.appendChild(element);
        }

        if (yOk) {
            arrow("M16 5 L12.5 9.5 H19.5 Z");
            arrow("M16 27 L12.5 22.5 H19.5 Z");
        }
        if (xOk) {
            arrow("M5 16 L9.5 12.5 V19.5 Z");
            arrow("M27 16 L22.5 12.5 V19.5 Z");
        }
        const center = document.createElementNS(ns, "circle");
        center.setAttribute("cx", "16");
        center.setAttribute("cy", "16");
        center.setAttribute("r", "2.6");
        center.setAttribute("fill", "#2f5be8");
        svg.appendChild(center);
        host.appendChild(svg);
        (document.body || document.documentElement).appendChild(host);
        return host;
    }

    function updateCursor(dx, dy) {
        const ax = Math.abs(dx);
        const ay = Math.abs(dy);
        if (ax < DEADZONE && ay < DEADZONE) {
            document.documentElement.style.cursor = "all-scroll";
            return;
        }
        if (canScrollY && !canScrollX) {
            document.documentElement.style.cursor = dy < 0 ? "n-resize" : "s-resize";
        } else if (canScrollX && !canScrollY) {
            document.documentElement.style.cursor = dx < 0 ? "w-resize" : "e-resize";
        } else if (ax > ay * 2) {
            document.documentElement.style.cursor = dx < 0 ? "w-resize" : "e-resize";
        } else if (ay > ax * 2) {
            document.documentElement.style.cursor = dy < 0 ? "n-resize" : "s-resize";
        } else if ((dx < 0 && dy < 0) || (dx > 0 && dy > 0)) {
            document.documentElement.style.cursor = "nwse-resize";
        } else {
            document.documentElement.style.cursor = "nesw-resize";
        }
    }

    function speedFor(delta) {
        const abs = Math.abs(delta);
        if (abs <= DEADZONE) return 0;
        const dist = abs - DEADZONE;
        const speed = Math.min(MAX_SPEED, dist * 18 + dist * dist * 0.35);
        return delta < 0 ? -speed : speed;
    }

    let lastFrame = 0;
    function tick(now) {
        rafId = 0;
        if (!active) return;
        const dt = lastFrame ? Math.min(0.05, (now - lastFrame) / 1000) : 1 / 60;
        lastFrame = now;
        const dx = canScrollX ? curX - originX : 0;
        const dy = canScrollY ? curY - originY : 0;
        const vx = speedFor(dx);
        const vy = speedFor(dy);
        // 1 px'ten küçük adımlar biriktirilir; yoksa yavaş hızda sayfa hiç kımıldamaz.
        accX += vx * dt;
        accY += vy * dt;
        const stepX = Math.trunc(accX);
        const stepY = Math.trunc(accY);
        if (stepX) { scrollAxis("x", stepX); accX -= stepX; }
        if (stepY) { scrollAxis("y", stepY); accY -= stepY; }
        updateCursor(dx, dy);
        if (vx !== 0 || vy !== 0)
            rafId = window.requestAnimationFrame(tick);
        else
            lastFrame = 0;
    }

    function stop() {
        if (!active) return;
        active = false;
        if (rafId) {
            window.cancelAnimationFrame(rafId);
            rafId = 0;
        }
        if (indicator && indicator.parentNode) {
            indicator.parentNode.removeChild(indicator);
        }
        indicator = null;
        document.documentElement.style.cursor = prevCursor;
        chain = [];
    }

    // Tıklanabilir öğelerden yalnız linkler (ve link içindeki görseller) basılı tutup sürüklemeyle kaydırır:
    // kısa orta tık yine yeni sekmede açar. Düğme, alan, video gibi öğelere hiç karışılmaz.
    function linkOnly(el) {
        let link = false;
        while (el && el !== document.body && el !== document.documentElement) {
            const tag = el.tagName;
            if (tag === "BUTTON" || tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" ||
                    tag === "VIDEO" || tag === "AUDIO" || el.isContentEditable ||
                    el.getAttribute?.("role") === "button") return false;
            if (tag === "A" || el.getAttribute?.("role") === "link") link = true;
            el = el.parentElement;
        }
        return link;
    }

    let pending = null;   // link üstünde orta tuşa basıldı; sürüklenirse kaydırmaya döner
    let swallowClick = false;

    function begin(target, x, y, holding) {
        const start = target && target.nodeType === 1 ? target : target && target.parentElement;
        const found = scrollChain(start || root());
        if (!found.length) return false;
        active = true;
        dragged = holding;
        originX = x;
        originY = y;
        curX = x;
        curY = y;
        chain = found;
        accX = 0;
        accY = 0;
        const r = root();
        canScrollY = found.some((el) => el === r ? r.scrollHeight > window.innerHeight + 1 : overflows(el, "y"));
        canScrollX = found.some((el) => el === r ? r.scrollWidth > window.innerWidth + 1 : overflows(el, "x"));
        prevCursor = document.documentElement.style.cursor || "";
        indicator = createIndicator(originX, originY, canScrollX, canScrollY);
        document.documentElement.style.cursor = "all-scroll";
        return true;
    }

    window.addEventListener("mousedown", (e) => {
        if (active) {
            e.preventDefault();
            e.stopPropagation();
            stop();
            return;
        }
        pending = null;
        if (e.button !== 1) return;
        const target = (e.composedPath && e.composedPath()[0]) || e.target;
        if (isInteractive(e.target)) {
            if (linkOnly(e.target)) pending = { target, x: e.clientX, y: e.clientY };
            return;
        }
        if (begin(target, e.clientX, e.clientY, false)) e.preventDefault();
    }, true);

    window.addEventListener("mousemove", (e) => {
        if (pending) {
            if (!(e.buttons & 4)) { pending = null; return; }
            if (Math.hypot(e.clientX - pending.x, e.clientY - pending.y) > DRAG_THRESHOLD) {
                const p = pending;
                pending = null;
                if (begin(p.target, p.x, p.y, true)) swallowClick = true;
            }
        }
        if (!active) return;
        curX = e.clientX;
        curY = e.clientY;
        if (!dragged && Math.hypot(curX - originX, curY - originY) > DRAG_THRESHOLD) {
            dragged = true;
        }
        if (!rafId) { lastFrame = 0; rafId = window.requestAnimationFrame(tick); }
    }, true);

    window.addEventListener("mouseup", (e) => {
        if (e.button === 1) pending = null;
        if (!active) return;
        if (e.button === 1 && dragged) {
            e.preventDefault();
            stop();
        }
    }, true);

    window.addEventListener("auxclick", (e) => {
        if (e.button === 1 && (active || swallowClick)) {
            // Sürükleyerek kaydırma bitti: link yeni sekmede açılmasın.
            e.preventDefault();
            e.stopPropagation();
        }
        swallowClick = false;
    }, true);

    window.addEventListener("wheel", () => { if (active) stop(); }, { passive: true, capture: true });
    window.addEventListener("keydown", (e) => {
        if (active && (e.key === "Escape" || e.key === "Control" || e.key === "Alt")) {
            stop();
        }
    }, true);
    window.addEventListener("blur", stop);

    // Sayfa yalnız dikey kaydırma çubuğunun genişliği kadar yana taşıyorsa (genişliği 100vw verilmiş öğeler)
    // gereksiz yatay çubuk çıkar ve sayfa pencereye oturmaz. O durumda yatay taşma kırpılır; gerçekten yana
    // kaydırılan sayfalara dokunulmaz.
    let fitTimer = 0;
    function fitWidth() {
        fitTimer = 0;
        const d = document.documentElement;
        if (!d || !document.body || d.dataset.gezerFit === "1") return;
        const gutter = window.innerWidth - d.clientWidth;
        const extra = d.scrollWidth - d.clientWidth;
        if (gutter > 0 && extra > 0 && extra <= gutter + 2) {
            d.style.setProperty("overflow-x", "clip", "important");
            d.dataset.gezerFit = "1";
        }
    }
    const scheduleFit = (ms) => { if (!fitTimer) fitTimer = setTimeout(fitWidth, ms); };
    scheduleFit(0);
    window.addEventListener("load", () => scheduleFit(50));
    setTimeout(() => scheduleFit(0), 1500);
    window.addEventListener("resize", () => scheduleFit(200));
    document.addEventListener("visibilitychange", () => { if (document.hidden) stop(); });
})();
