(() => {
    if (window.__gezerAutofillInstalled) return;
    if (window !== window.top || !["https:", "http:"].includes(location.protocol)) return;
    window.__gezerAutofillInstalled = true;

    let receiver = null;
    let pending = null;
    if (typeof QWebChannel === "function" && globalThis.qt?.webChannelTransport) {
        new QWebChannel(qt.webChannelTransport, (channel) => {
            receiver = channel.objects.credentials;
            if (receiver && pending) receiver.capture(...pending);
            pending = null;
        });
    }

    function loginPassword(el) {
        return el && !el.disabled && !el.readOnly && el.autocomplete !== "new-password" && isVisible(el);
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
        const userEl = findUsernameField(passEl);
        const username = userEl?.value.trim();
        const password = passEl.value;
        if (!username || !password) return;
        const key = username + "\0" + password;
        if (key === lastSentKey) return;
        lastSentKey = key;
        if (receiver) receiver.capture(location.origin, username, password);
        else pending = [location.origin, username, password];
    }

    document.addEventListener("submit", (event) => {
        if (!event.isTrusted) return;
        const passEl = event.target?.querySelector?.('input[type="password"]');
        if (passEl) reportCredentials(passEl);
    }, true);

    document.addEventListener("click", (event) => {
        if (!event.isTrusted) return;
        const button = event.target?.closest?.('button, input[type="submit"], input[type="button"], [role="button"]');
        const scope = button?.form || button?.closest("form, section, main") || document;
        const passEl = Array.from(scope.querySelectorAll('input[type="password"]')).find(loginPassword);
        if (button && passEl && button === findSubmitButton(passEl)) reportCredentials(passEl);
    }, true);

    document.addEventListener("keydown", (event) => {
        if (!event.isTrusted || event.key !== "Enter" || !event.target?.matches?.("input")) return;
        const passEl = (event.target.form || document).querySelector('input[type="password"]');
        if (passEl && (event.target === passEl || event.target === findUsernameField(passEl)))
            reportCredentials(passEl);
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
