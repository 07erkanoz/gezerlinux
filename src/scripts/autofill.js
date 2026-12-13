(() => {
    if (window.__gezerAutofillInstalled) return;
    if (window !== window.top || !["https:", "http:"].includes(location.protocol)) return;
    // Google hesap girişi kendi alanlarını izler; araya girmeyelim.
    if (/^accounts\.google\.com\.?$/i.test(location.hostname)) return;
    window.__gezerAutofillInstalled = true;

    let receiver = null;
    let pending = null;
    let pendingNotification = null;
    if (/^https:\/\/(www\.)?avukatos\.com\.tr$/.test(location.origin)) {
        addEventListener("message", (event) => {
            const message = event.data;
            if (event.source !== window || event.origin !== location.origin ||
                message?.channel !== "gezer-avukatos-notifications") return;
            const { action, key, endpoint } = message;
            if (action !== "bildirimIptal" &&
                (action !== "bildirimAbone" || typeof key !== "string" || key.length !== 43 ||
                 typeof endpoint !== "string" || endpoint.length > 80)) return;
            const args = [location.origin, action, key || "", endpoint || ""];
            if (receiver) receiver.avukatosNotification(...args);
            else pendingNotification = args;
        });
    }
    if (typeof QWebChannel === "function" && globalThis.qt?.webChannelTransport) {
        new QWebChannel(qt.webChannelTransport, (channel) => {
            receiver = channel.objects.credentials;
            if (receiver && pending) receiver.capture(...pending);
            pending = null;
            if (receiver && pendingNotification) receiver.avukatosNotification(...pendingNotification);
            pendingNotification = null;
        });
    }

    function loginPassword(el) {
        if (!el || el.disabled || el.readOnly || !isVisible(el)) return false;
        // "new-password" çoğu zaman kayıt formudur; ama e-Devlet gibi siteler girişte de koyar.
        // Formda tek şifre alanı varsa giriş sayılır.
        if (el.autocomplete === "new-password") {
            const scope = el.form || document;
            return scope.querySelectorAll('input[type="password"]').length === 1;
        }
        return true;
    }

    const nativeInputValueSetter = Object.getOwnPropertyDescriptor(
        window.HTMLInputElement.prototype,
        "value"
    )?.set;

    function isVisible(el) {
        if (!el) return false;
        const rect = el.getBoundingClientRect();
        if (rect.width < 2 || rect.height < 2) return false;
        const style = window.getComputedStyle(el);
        return style.visibility !== "hidden" && style.display !== "none" && style.opacity !== "0";
    }

    function setInputValue(el, value) {
        if (!el) return;
        el.focus();
        if (nativeInputValueSetter) {
            nativeInputValueSetter.call(el, value);
        } else {
            el.value = value;
        }
        el.dispatchEvent(new Event("input", { bubbles: true }));
        el.dispatchEvent(new Event("change", { bubbles: true }));
    }

    function findUsernameField(passEl) {
        const root = passEl.form || document;
        const candidates = Array.from(
            root.querySelectorAll(
                'input[type="email"], input[type="text"], input[type="tel"], input[type="number"], input:not([type])'
            )
        ).filter((el) => el !== passEl && !el.disabled && !el.readOnly && isVisible(el));

        if (!candidates.length) return null;

        // Önce şifre alanından hemen önce gelen ve kullanıcı adı/email/TC gibi görünen alanı seç
        const beforePass = candidates.filter(
            (el) => (el.compareDocumentPosition(passEl) & Node.DOCUMENT_POSITION_FOLLOWING) !== 0
        );
        const pool = beforePass.length ? beforePass : candidates;

        const score = (el) => {
            let s = 0;
            const hay = `${el.name} ${el.id} ${el.autocomplete} ${el.placeholder}`.toLowerCase();
            if (el.type === "email" || el.autocomplete === "username") s += 5;
            if (/user|mail|login|kullanici|eposta|tc|kimlik|sicil|account/.test(hay)) s += 4;
            if (/search|ara|captcha|dogrulama|code|otp/.test(hay)) s -= 10;
            return s;
        };

        pool.sort((a, b) => score(b) - score(a));
        return score(pool[0]) >= 0 ? pool[0] : pool[pool.length - 1];
    }

    // İki adımlı girişler (Amazon, Google, Microsoft): şifre sayfasında kullanıcı adı alanı yoktur.
    // Önceki adımda yazılanı oturum boyunca hatırla; sayfanın gizli alanına da bak.
    const USER_KEY = "__gezer_last_username";
    function looksLikeUser(el) {
        const hay = `${el.name} ${el.id} ${el.autocomplete} ${el.placeholder} ${el.type}`.toLowerCase();
        return el.type === "email" || el.autocomplete === "username" ||
               /user|mail|login|kullanici|eposta|tc|kimlik|sicil|account|phone|telefon|gsm/.test(hay);
    }
    function rememberUser(el) {
        const v = el?.value?.trim();
        if (!v || v.length > 200 || !looksLikeUser(el)) return;
        try { sessionStorage.setItem(USER_KEY, JSON.stringify({ v, t: Date.now() })); } catch (_) {}
    }
    function rememberedUser() {
        try {
            const r = JSON.parse(sessionStorage.getItem(USER_KEY) || "null");
            if (r && Date.now() - r.t < 15 * 60 * 1000) return r.v;
        } catch (_) {}
        return "";
    }
    function usernameFor(passEl) {
        const visible = findUsernameField(passEl);
        if (visible?.value.trim()) return visible.value.trim();
        const root = passEl.form || document;
        const hidden = Array.from(root.querySelectorAll('input[type="hidden"], input[type="email"], input[autocomplete="username"]'))
            .find((el) => el.value && looksLikeUser(el) && el.value.length < 200);
        if (hidden) return hidden.value.trim();
        return rememberedUser();
    }

    function findSubmitButton(passEl) {
        const form = passEl.form;
        const scope = form || passEl.closest("section, main, div") || document;
        const direct = scope.querySelector(
            'button[type="submit"], input[type="submit"]'
        );
        if (direct && isVisible(direct) && !direct.disabled) return direct;

        const buttons = Array.from(scope.querySelectorAll('button, input[type="button"], a[role="button"]'))
            .filter((el) => isVisible(el) && !el.disabled);
        for (const btn of buttons) {
            const text = (btn.innerText || btn.value || btn.getAttribute("aria-label") || "").toLowerCase();
            if (/giriş|giris|oturum|login|sign in|log in|devam|tamam|submit/.test(text)) {
                return btn;
            }
        }
        return null;
    }

    let lastSentKey = "";
    function reportCredentials(passEl) {
        if (!loginPassword(passEl) || !passEl.value || window.__gezerSubmitting) return;
        const username = usernameFor(passEl);
        const password = passEl.value;
        if (!username || !password) return;
        const key = username + "\0" + password;
        if (key === lastSentKey) return;
        lastSentKey = key;
        if (receiver) receiver.capture(location.origin, username, password);
        else pending = [location.origin, username, password];
    }
    function filledPassword(scope) {
        return Array.from((scope || document).querySelectorAll('input[type="password"]'))
            .find((el) => loginPassword(el) && el.value);
    }
    function reportAny() {
        const passEl = filledPassword(document);
        if (passEl) reportCredentials(passEl);
    }

    document.addEventListener("submit", (event) => {
        if (!event.isTrusted) return;
        const form = event.target;
        rememberForm(form);
        const passEl = filledPassword(form) || filledPassword(document);
        if (passEl) reportCredentials(passEl);
        else for (const el of form.querySelectorAll?.("input") || []) rememberUser(el);
    }, true);

    // JS ile gönderen siteler (fetch/XHR, form yok): giriş/devam düğmesine tıklama da gönderimdir.
    document.addEventListener("click", (event) => {
        if (!event.isTrusted) return;
        const button = event.target?.closest?.('button, input[type="submit"], input[type="button"], input[type="image"], [role="button"], a');
        if (!button) return;
        const text = (button.innerText || button.value || button.getAttribute("aria-label") || "").toLowerCase();
        const submitLike = button.type === "submit" || /giriş|giris|oturum|login|sign|log in|devam|ileri|next|continue|tamam|onay/.test(text);
        if (!submitLike) return;
        rememberForm(button.form || button.closest("form") || document);
        const scope = button.form || button.closest("form") || document;
        const passEl = filledPassword(scope) || filledPassword(document);
        if (passEl) reportCredentials(passEl);
        else for (const el of scope.querySelectorAll("input")) rememberUser(el);
    }, true);

    document.addEventListener("keydown", (event) => {
        if (!event.isTrusted || event.key !== "Enter" || !event.target?.matches?.("input")) return;
        const input = event.target;
        rememberForm(input.form || document);
        rememberUser(input);
        const passEl = filledPassword(input.form || document) || filledPassword(document);
        if (passEl) reportCredentials(passEl);
    }, true);

    document.addEventListener("change", (event) => {
        if (event.isTrusted && event.target?.matches?.("input")) rememberUser(event.target);
    }, true);

    // Sayfa giderken (giriş sonrası yönlendirme) dolu şifre alanı kaldıysa son bir kez yakala.
    window.addEventListener("pagehide", reportAny, true);
    window.addEventListener("beforeunload", reportAny, true);

    // ── Form hatırlama: TC, telefon, e-posta gibi şifresiz alanlar ─────────────────
    // Gönderilen değerler bu sitenin kendi deposunda tutulur (yalnızca o siteye yazdığın değerler);
    // alana odaklanınca Chromium'un kendi öneri listesi (datalist) çıkar.
    const FORM_KEY = "__gezer_form_history";
    function fieldKey(el) {
        return (el.name || el.id || el.autocomplete || el.placeholder || "").toLowerCase().slice(0, 80);
    }
    function rememberable(el) {
        if (!el || el.disabled || el.readOnly || !["text", "email", "tel", "number", "search", ""].includes(el.type)) return false;
        if (el.type === "search") return false;
        const hay = `${el.name} ${el.id} ${el.autocomplete} ${el.placeholder}`.toLowerCase();
        if (/captcha|dogrulama|doğrulama|code|kod|otp|sms|token|pin|cvv|cvc|card|kart|iban|search|ara\b/.test(hay)) return false;
        if (el.autocomplete === "off" && !looksLikeUser(el)) return false;
        return !!fieldKey(el);
    }
    function readHistory() {
        try { return JSON.parse(localStorage.getItem(FORM_KEY) || "{}") || {}; } catch (_) { return {}; }
    }
    function rememberForm(scope) {
        if (!scope?.querySelectorAll) return;
        const hist = readHistory();
        let changed = false;
        for (const el of scope.querySelectorAll("input")) {
            const v = el.value?.trim();
            if (!v || v.length > 120 || !rememberable(el) || !isVisible(el)) continue;
            const k = fieldKey(el);
            const list = (hist[k] || []).filter((x) => x !== v);
            list.unshift(v);
            hist[k] = list.slice(0, 6);
            changed = true;
        }
        if (changed) try { localStorage.setItem(FORM_KEY, JSON.stringify(hist)); } catch (_) {}
    }
    let listSeq = 0;
    document.addEventListener("focusin", (event) => {
        const el = event.target;
        if (!event.isTrusted || !(el instanceof HTMLInputElement) || !rememberable(el)) return;
        const values = readHistory()[fieldKey(el)];
        if (!values?.length || (el.getAttribute("list") && !el.dataset.gezerList)) return;
        let dl = el.dataset.gezerList && document.getElementById(el.dataset.gezerList);
        if (!dl) {
            dl = document.createElement("datalist");
            dl.id = "__gezer_dl_" + (++listSeq);
            document.body.appendChild(dl);
            el.dataset.gezerList = dl.id;
            el.setAttribute("list", dl.id);
        }
        dl.replaceChildren(...values.map((v) => Object.assign(document.createElement("option"), { value: v })));
    }, true);

    // Dışarıdan (QML runJavaScript) çağrılan doldurma + isteğe bağlı otomatik giriş
    let fillObserver = null;
    window.__gezerFill = (origin, username, password, autoLogin, force) => {
        if (location.origin !== origin) return false;
        fillObserver?.disconnect();
        fillObserver = null;
        const tryFill = () => {
            const passFields = Array.from(document.querySelectorAll('input[type="password"]')).filter(loginPassword);
            if (!passFields.length) return false;

            const passEl = passFields[0];
            const userEl = findUsernameField(passEl);

            if (!force && ((passEl.value && passEl.value !== password) ||
                           (userEl?.value && userEl.value !== username))) return true;

            if (userEl && (force || !userEl.value)) {
                setInputValue(userEl, username);
            }
            setInputValue(passEl, password);

            if (autoLogin && userEl) {
                const lockKey = "__gezer_autologin_done_" + location.origin;
                setTimeout(() => {
                    if (!loginPassword(passEl) || passEl.value !== password || userEl.value !== username) return;
                    if (!force) {
                        try {
                            if (sessionStorage.getItem(lockKey)) return;
                            sessionStorage.setItem(lockKey, "1");
                        } catch (_) { return; }
                    }
                    window.__gezerSubmitting = true;
                    try {
                        const btn = findSubmitButton(passEl);
                        if (btn) btn.click();
                        else if (passEl.form) passEl.form.requestSubmit();
                    } finally {
                        window.__gezerSubmitting = false;
                    }
                }, 180);
            }
            return true;
        };

        if (tryFill()) return true;

        // SPA sayfaları için form sonradan gelirse 6 saniye boyunca izle
        const observer = new MutationObserver(() => {
            if (tryFill()) observer.disconnect();
        });
        fillObserver = observer;
        observer.observe(document.documentElement, { childList: true, subtree: true });
        setTimeout(() => observer.disconnect(), 6000);
        return false;
    };
})();
