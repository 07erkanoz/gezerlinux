(() => {
    if (window.__gezerAutofillInstalled) return;
    window.__gezerAutofillInstalled = true;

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
        if (!passEl || !passEl.value) return;
        const userEl = findUsernameField(passEl);
        const username = userEl ? userEl.value.trim() : "";
        const password = passEl.value;
        if (!username || !password) return;
        const key = `${location.origin}\0${username}\0${password}`;
        if (key === lastSentKey) return;
        lastSentKey = key;
        console.debug(
            "__GEZER_CRED__:" +
                JSON.stringify({
                    origin: location.origin,
                    username,
                    password,
                })
        );
    }

    function scanAndReport() {
        const passFields = document.querySelectorAll('input[type="password"]');
        for (const passEl of passFields) {
            if (passEl.value) {
                reportCredentials(passEl);
                return;
            }
        }
    }

    document.addEventListener("submit", (e) => {
        const form = e.target;
        if (!form || !form.querySelector) return;
        const passEl = form.querySelector('input[type="password"]');
        if (passEl) reportCredentials(passEl);
    }, true);

    document.addEventListener("click", (e) => {
        const btn = e.target?.closest?.('button, input[type="submit"], input[type="button"], [role="button"]');
        if (btn) scanAndReport();
    }, true);

    document.addEventListener("keydown", (e) => {
        if (e.key === "Enter" && e.target?.tagName === "INPUT") {
            scanAndReport();
        }
    }, true);

    // Dışarıdan (QML runJavaScript) çağrılan doldurma + isteğe bağlı otomatik giriş
    window.__gezerFill = (username, password, autoLogin, force) => {
        const tryFill = () => {
            const passFields = Array.from(document.querySelectorAll('input[type="password"]')).filter(
                (el) => !el.disabled && !el.readOnly && isVisible(el)
            );
            if (!passFields.length) return false;

            const passEl = passFields[0];
            const userEl = findUsernameField(passEl);

            if (!force && passEl.value && passEl.value !== password) {
                return true;
            }

            if (userEl && (force || !userEl.value)) {
                setInputValue(userEl, username);
            }
            setInputValue(passEl, password);

            if (autoLogin) {
                const lockKey = "__gezer_autologin_done_" + location.origin;
                if (!sessionStorage.getItem(lockKey)) {
                    sessionStorage.setItem(lockKey, "1");
                    setTimeout(() => {
                        const btn = findSubmitButton(passEl);
                        if (btn) {
                            btn.click();
                        } else if (passEl.form) {
                            if (passEl.form.requestSubmit) passEl.form.requestSubmit();
                            else passEl.form.submit();
                        }
                    }, 180);
                }
            }
            return true;
        };

        if (tryFill()) return true;

        // SPA sayfaları için form sonradan gelirse 6 saniye boyunca izle
        const observer = new MutationObserver(() => {
            if (tryFill()) observer.disconnect();
        });
        observer.observe(document.documentElement, { childList: true, subtree: true });
        setTimeout(() => observer.disconnect(), 6000);
        return false;
    };
})();
