(() => {
    if (window.__gezerSmartScrollInstalled) return;
    window.__gezerSmartScrollInstalled = true;

    const DEADZONE = 10;
    const DRAG_THRESHOLD = 12;
    const MAX_SPEED = 42;

    let active = false;
    let originX = 0;
    let originY = 0;
    let curX = 0;
    let curY = 0;
    let targetEl = null;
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

    function findScrollable(el) {
        let node = el;
        while (node && node !== document.body && node !== document.documentElement) {
            const style = window.getComputedStyle(node);
            const oy = style.overflowY;
            const ox = style.overflowX;
            const yOk = (oy === "auto" || oy === "scroll") && node.scrollHeight > node.clientHeight + 2;
            const xOk = (ox === "auto" || ox === "scroll") && node.scrollWidth > node.clientWidth + 2;
            if (yOk || xOk) {
                return { el: node, x: xOk, y: yOk };
            }
            node = node.parentElement;
        }
        const root = document.scrollingElement || document.documentElement;
        const yOk = root.scrollHeight > window.innerHeight + 2;
        const xOk = root.scrollWidth > window.innerWidth + 2;
        if (yOk || xOk) {
            return { el: root, x: xOk, y: yOk };
        }
        return null;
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

        const stroke = dark ? "#f2f2f3" : "#16191e";
        const arrows = [
            yOk ? `<path d="M16 5 L12.5 9.5 H19.5 Z" fill="${stroke}"/>` : "",
            yOk ? `<path d="M16 27 L12.5 22.5 H19.5 Z" fill="${stroke}"/>` : "",
            xOk ? `<path d="M5 16 L9.5 12.5 V19.5 Z" fill="${stroke}"/>` : "",
            xOk ? `<path d="M27 16 L22.5 12.5 V19.5 Z" fill="${stroke}"/>` : "",
            `<circle cx="16" cy="16" r="2.6" fill="#2f5be8"/>`,
        ].join("");

        host.innerHTML = `<svg width="32" height="32" viewBox="0 0 32 32" xmlns="http://www.w3.org/2000/svg">${arrows}</svg>`;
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
        const speed = Math.min(MAX_SPEED, dist * 0.14 + (dist * dist) * 0.0014);
        return delta < 0 ? -speed : speed;
    }

    function tick() {
        if (!active) return;
        const dx = canScrollX ? curX - originX : 0;
        const dy = canScrollY ? curY - originY : 0;
        const vx = speedFor(dx);
        const vy = speedFor(dy);
        if (vx !== 0 || vy !== 0) {
            if (targetEl === document.scrollingElement || targetEl === document.documentElement || targetEl === document.body) {
                window.scrollBy(vx, vy);
            } else if (targetEl) {
                targetEl.scrollLeft += vx;
                targetEl.scrollTop += vy;
            }
        }
        updateCursor(dx, dy);
        rafId = window.requestAnimationFrame(tick);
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
        targetEl = null;
    }

    window.addEventListener("mousedown", (e) => {
        if (active) {
            e.preventDefault();
            e.stopPropagation();
            stop();
            return;
        }
        if (e.button !== 1) return;
        if (isInteractive(e.target)) return;

        const found = findScrollable(e.target);
        if (!found) return;

        e.preventDefault();
        active = true;
        dragged = false;
        originX = e.clientX;
        originY = e.clientY;
        curX = e.clientX;
        curY = e.clientY;
        targetEl = found.el;
        canScrollX = found.x;
        canScrollY = found.y;
        prevCursor = document.documentElement.style.cursor || "";
        indicator = createIndicator(originX, originY, canScrollX, canScrollY);
        document.documentElement.style.cursor = "all-scroll";
        rafId = window.requestAnimationFrame(tick);
    }, true);

    window.addEventListener("mousemove", (e) => {
        if (!active) return;
        curX = e.clientX;
        curY = e.clientY;
        if (!dragged && Math.hypot(curX - originX, curY - originY) > DRAG_THRESHOLD) {
            dragged = true;
        }
    }, true);

    window.addEventListener("mouseup", (e) => {
        if (!active) return;
        if (e.button === 1 && dragged) {
            e.preventDefault();
            stop();
        }
    }, true);

    window.addEventListener("auxclick", (e) => {
        if (active && e.button === 1) {
            e.preventDefault();
        }
    }, true);

    window.addEventListener("wheel", () => { if (active) stop(); }, { passive: true, capture: true });
    window.addEventListener("keydown", (e) => {
        if (active && (e.key === "Escape" || e.key === "Control" || e.key === "Alt")) {
            stop();
        }
    }, true);
    window.addEventListener("blur", stop);
})();
