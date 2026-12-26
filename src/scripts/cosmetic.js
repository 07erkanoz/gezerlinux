// Reklam kutusu gizleme (yalıtılmış dünya). Veriyi filters.rs doldurur.
(() => {
    const data = __GEZER_DATA__;
    if (location.hostname !== data.host || window.__gezerCosmetic) return;

    // adoptedStyleSheets sayfanın içerik güvenlik politikasına (CSP) takılmaz.
    const sheet = new CSSStyleSheet();
    const attach = () => {
        if (!document.adoptedStyleSheets.includes(sheet))
            document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
    };
    // Kurallar tek tek eklenir: geçersiz bir seçici ötekileri bozmaz.
    const addRule = (selector, style) => {
        try { sheet.insertRule(`${selector}{${style}}`, sheet.cssRules.length); } catch (_) {}
    };
    const hide = (selectors) => {
        for (const s of selectors) addRule(s, "display:none!important");
        attach();
    };

    // "metin" ya da "/desen/bayrak"
    const matcher = (raw) => {
        const m = /^\/(.+)\/([a-z]*)$/s.exec(raw);
        if (m) {
            const re = new RegExp(m[1], m[2].replace(/[gy]/g, ""));
            return (text) => re.test(text);
        }
        return (text) => text.includes(raw);
    };
    const unquote = (s) => s.trim().replace(/^(["'])(.*)\1$/s, "$2");
    const cssMatcher = (arg, pseudo) => {
        const colon = arg.indexOf(":");
        const name = arg.slice(0, colon).trim(), value = arg.slice(colon + 1).trim();
        const isRegex = /^\/.+\/[a-z]*$/s.test(value);
        const test = isRegex ? matcher(value) : (text) => text === value;
        return (el) => test(getComputedStyle(el, pseudo).getPropertyValue(name));
    };
    const attrMatcher = (arg) => {
        const eq = arg.indexOf("=");
        const nameRaw = unquote(eq < 0 ? arg : arg.slice(0, eq));
        const nameTest = /^\/.+\/[a-z]*$/s.test(nameRaw) ? matcher(nameRaw) : (n) => n === nameRaw;
        const valueRaw = eq < 0 ? null : unquote(arg.slice(eq + 1));
        const valueTest = valueRaw === null ? () => true
            : /^\/.+\/[a-z]*$/s.test(valueRaw) ? matcher(valueRaw) : (v) => v === valueRaw;
        return (el) => [...el.attributes].some((a) => nameTest(a.name) && valueTest(a.value));
    };
    // Her adım eleman kümesini alıp yenisini döndürür. Bilinmeyen adım kuralı devre dışı bırakır.
    const compileStep = ({ type, arg }, first) => {
        const filter = (test) => (els) => els.filter(test);
        switch (type) {
        case "css-selector":
            if (first) return () => [...document.querySelectorAll(arg)];
            return (els) => els.flatMap((el) => {
                // Zincirde kalan seçici: ":not(.x)" elemanın kendisine, " > a" alt elemanlarına bakar.
                if (/^[\s>+~]/.test(arg)) return [...el.querySelectorAll(":scope " + arg)];
                return el.matches(arg) ? [el] : [];
            });
        case "has-text": { const test = matcher(unquote(arg)); return filter((el) => test(el.textContent)); }
        case "min-text-length": return filter((el) => el.textContent.length >= Number(arg));
        case "matches-path": { const test = matcher(arg); return (els) => test(location.pathname + location.search) ? els : []; }
        case "matches-css": return filter(cssMatcher(arg, null));
        case "matches-css-before": return filter(cssMatcher(arg, "::before"));
        case "matches-css-after": return filter(cssMatcher(arg, "::after"));
        case "matches-attr": return filter(attrMatcher(arg));
        case "upward": {
            const n = Number(arg);
            return (els) => els.map((el) => {
                if (!Number.isInteger(n)) return el.parentElement?.closest(arg);
                for (let i = 0; el && i < n; i++) el = el.parentElement;
                return el;
            }).filter((el) => el && el !== document.documentElement && el !== document.body);
        }
        case "xpath":
            return (els) => (first ? [document] : els).flatMap((root) => {
                const r = document.evaluate(arg, root, null, XPathResult.ORDERED_NODE_SNAPSHOT_TYPE, null);
                return Array.from({ length: r.snapshotLength }, (_, i) => r.snapshotItem(i)).filter((n) => n instanceof Element);
            });
        }
        throw new Error("desteklenmeyen adım");
    };
    const act = (el, action) => {
        switch (action?.type) {
        case undefined: el.style.setProperty("display", "none", "important"); break;
        case "remove": el.remove(); break;
        case "remove-attr": el.removeAttribute(action.arg); break;
        case "remove-class": el.classList.remove(action.arg); break;
        case "style":
            for (const part of action.arg.split(";")) {
                const colon = part.indexOf(":");
                if (colon < 0) continue;
                const value = part.slice(colon + 1).trim();
                el.style.setProperty(part.slice(0, colon).trim(), value.replace(/\s*!important$/, ""),
                                     value.endsWith("!important") ? "important" : "");
            }
        }
    };

    const rules = [];
    for (const { selector, action } of data.procedural) {
        if (selector.length === 1 && selector[0].type === "css-selector" && (!action || action.type === "style")) {
            addRule(selector[0].arg, action ? action.arg : "display:none!important");
            continue;
        }
        try { rules.push({ steps: selector.map((s, i) => compileStep(s, i === 0)), action }); } catch (_) {}
    }
    const runProcedural = () => {
        for (const { steps, action } of rules) {
            try {
                let els = [];
                for (const step of steps) els = step(els);
                for (const el of new Set(els)) act(el, action);
            } catch (_) {}
        }
    };

    // Genel kurallar on binlerce: sayfada gerçekten geçen sınıf ve kimlikler Gezer'e bildirilir,
    // Gezer yalnız onlara karşılık gelen seçicileri geri gönderir (yalnız ana çerçeve).
    const generic = data.generic && window === window.top;
    const seenClasses = new Set(), seenIds = new Set();
    let classes = [], ids = [];
    // Aynı class metni tekrar tekrar gelir: ayrıştırmadan önce metnin kendisine bakılır.
    const seenText = new Set();
    const collect = (el) => {
        if (el.id && !seenIds.has(el.id)) { seenIds.add(el.id); ids.push(el.id); }
        const text = el.getAttribute("class");
        if (!text || seenText.has(text)) return;
        if (seenText.size > 20000) seenText.clear();
        seenText.add(text);
        for (const c of el.classList || [])
            if (!seenClasses.has(c)) { seenClasses.add(c); classes.push(c); }
    };
    const report = () => {
        while (classes.length || ids.length)
            console.info("__GEZER_COSMETIC__:" + JSON.stringify({
                host: data.host, classes: classes.splice(0, 400), ids: ids.splice(0, 400)
            }));
    };

    let pending = false;
    let lastProcedural = 0;
    const flush = () => {
        pending = false;
        attach();
        if (generic) report();
        if (rules.length && performance.now() - lastProcedural > 400) {
            lastProcedural = performance.now();
            runProcedural();
        } else if (rules.length) schedule(400);
    };
    const schedule = (delay) => {
        if (pending) return;
        pending = true;
        setTimeout(flush, delay);
    };

    window.__gezerCosmetic = { hide };
    hide(data.hide);
    if (generic || rules.length) {
        new MutationObserver((records) => {
            if (generic) for (const r of records) {
                if (r.type === "attributes") { collect(r.target); continue; }
                for (const node of r.addedNodes) {
                    if (node.nodeType !== 1) continue;
                    collect(node);
                    for (const el of node.querySelectorAll("[id],[class]")) collect(el);
                }
            }
            schedule(60);
        }).observe(document, { childList: true, subtree: true, attributes: generic, attributeFilter: generic ? ["class", "id"] : undefined });
        for (const el of document.querySelectorAll("[id],[class]")) collect(el);
        schedule(0);
    }
})();
