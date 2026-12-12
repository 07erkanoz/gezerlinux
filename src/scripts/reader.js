(() => {
    const ID = "__gezer_reader_overlay";
    const existing = document.getElementById(ID);
    if (existing) {
        existing.remove();
        document.documentElement.style.overflow = "";
        return false;
    }

    function pickRoot() {
        const candidates = [
            document.querySelector("article"),
            document.querySelector("main"),
            document.querySelector('[role="main"]'),
            document.body,
        ].filter(Boolean);
        let best = document.body;
        let bestLen = 0;
        for (const el of candidates) {
            const len = (el.innerText || "").trim().length;
            if (len > bestLen) {
                bestLen = len;
                best = el;
            }
        }
        return best;
    }

    const root = pickRoot();
    const title = (document.querySelector("h1")?.innerText || document.title || "").trim();
    const blocks = [];
    const seen = new Set();
    const nodes = root.querySelectorAll("h1, h2, h3, h4, p, li, blockquote, pre");
    for (const n of nodes) {
        if (n.closest("nav, header, footer, aside, script, style")) continue;
        const txt = (n.innerText || "").trim();
        if (txt.length < 25 && n.tagName === "P") continue;
        if (!txt || seen.has(txt)) continue;
        seen.add(txt);
        const tag = n.tagName.toLowerCase();
        const safe = txt.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        if (tag === "h1" || tag === "h2" || tag === "h3" || tag === "h4") {
            blocks.push(`<${tag} style="margin:1.3em 0 0.5em;line-height:1.3;">${safe}</${tag}>`);
        } else if (tag === "blockquote") {
            blocks.push(`<blockquote style="border-left:3px solid #2f5be8;padding-left:14px;margin:1em 0;opacity:0.9;font-style:italic;">${safe}</blockquote>`);
        } else if (tag === "pre") {
            blocks.push(`<pre style="padding:12px;border-radius:8px;overflow:auto;background:rgba(128,128,128,0.12);">${safe}</pre>`);
        } else {
            blocks.push(`<p style="margin:0 0 1em;">${safe}</p>`);
        }
    }

    if (!blocks.length) {
        const fallback = (root.innerText || "").trim();
        if (!fallback) return false;
        for (const part of fallback.split(/\n{2,}/)) {
            const safe = part.trim().replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
            if (safe) blocks.push(`<p style="margin:0 0 1em;">${safe}</p>`);
        }
    }

    const overlay = document.createElement("div");
    overlay.id = ID;
    let fontSize = 19;
    let theme = window.matchMedia?.("(prefers-color-scheme: dark)")?.matches ? "dark" : "light";

    const themes = {
        light: { bg: "#fafaf9", fg: "#1c1917", muted: "#57534e", bar: "#ffffff", border: "#e7e5e4" },
        sepia: { bg: "#f6efe2", fg: "#3b2f1e", muted: "#78664e", bar: "#efe5d3", border: "#dfd1b8" },
        dark: { bg: "#121316", fg: "#e7e7ea", muted: "#9a9aa3", bar: "#1a1b20", border: "#2c2e36" },
    };

    Object.assign(overlay.style, {
        position: "fixed",
        inset: "0",
        zIndex: "2147483646",
        overflowY: "auto",
        fontFamily: "Georgia, 'Noto Serif', serif",
        lineHeight: "1.72",
    });

    const safeTitle = title.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
    overlay.innerHTML = `
      <div id="__gr_bar" style="position:sticky;top:0;display:flex;align-items:center;gap:8px;padding:10px 20px;font-family:system-ui,sans-serif;font-size:13px;z-index:2;">
        <strong style="flex:1;">📖 Okuma Modu</strong>
        <button id="__gr_dec" style="padding:5px 10px;border-radius:8px;cursor:pointer;">A−</button>
        <button id="__gr_inc" style="padding:5px 10px;border-radius:8px;cursor:pointer;">A+</button>
        <button data-t="light" style="padding:5px 10px;border-radius:8px;cursor:pointer;">Açık</button>
        <button data-t="sepia" style="padding:5px 10px;border-radius:8px;cursor:pointer;">Sepia</button>
        <button data-t="dark" style="padding:5px 10px;border-radius:8px;cursor:pointer;">Koyu</button>
        <button id="__gr_close" style="padding:5px 12px;border-radius:8px;cursor:pointer;font-weight:600;">Kapat</button>
      </div>
      <article id="__gr_body" style="max-width:740px;margin:28px auto 80px;padding:0 24px;">
        <h1 style="font-size:1.7em;line-height:1.25;margin:0 0 10px;">${safeTitle}</h1>
        <div id="__gr_meta" style="font-family:system-ui,sans-serif;font-size:13px;margin-bottom:24px;">${location.hostname}</div>
        ${blocks.join("")}
      </article>
    `;

    const applyTheme = () => {
        const t = themes[theme];
        overlay.style.background = t.bg;
        overlay.style.color = t.fg;
        const bar = overlay.querySelector("#__gr_bar");
        bar.style.background = t.bar;
        bar.style.borderBottom = `1px solid ${t.border}`;
        bar.style.color = t.fg;
        overlay.querySelector("#__gr_meta").style.color = t.muted;
        overlay.querySelector("#__gr_body").style.fontSize = `${fontSize}px`;
        for (const btn of overlay.querySelectorAll("button")) {
            btn.style.background = t.bg;
            btn.style.color = t.fg;
            btn.style.border = `1px solid ${t.border}`;
        }
    };

    overlay.querySelector("#__gr_dec").onclick = () => { fontSize = Math.max(14, fontSize - 2); applyTheme(); };
    overlay.querySelector("#__gr_inc").onclick = () => { fontSize = Math.min(30, fontSize + 2); applyTheme(); };
    for (const btn of overlay.querySelectorAll("[data-t]")) {
        btn.onclick = () => { theme = btn.getAttribute("data-t"); applyTheme(); };
    }
    overlay.querySelector("#__gr_close").onclick = () => {
        overlay.remove();
        document.documentElement.style.overflow = "";
    };

    applyTheme();
    document.documentElement.style.overflow = "hidden";
    document.body.appendChild(overlay);
    return true;
})();
