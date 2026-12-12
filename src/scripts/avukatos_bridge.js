(() => {
    const ALLOWED = new Set([
        "https://avukatos.com.tr",
        "https://www.avukatos.com.tr",
        "http://localhost:5173",
        "http://127.0.0.1:5173",
    ]);
    if (!ALLOWED.has(window.location.origin)) return;

    // 1) AvukatOS UYAP Bağlantısı yerleşik köprüsü (avukatos-uyap-v1)
    if (!window.__gezerUyapKoprusu) {
        window.__gezerUyapKoprusu = true;
        const KANAL = "avukatos-uyap-v1";
        const ISLEMLER = new Set(["ping", "start", "poll", "finish", "cancel", "focus"]);

        const isaretle = () => {
            try {
                document.documentElement.dataset.avukatosUyap = "0.3.0";
            } catch (_) {}
        };
        if (document.documentElement) isaretle();
        else document.addEventListener("readystatechange", isaretle, { once: true });

        // Gezer QML tarafından cevap döndürmek için çağrılır
        window.__gezerUyapCevap = (id, result) => {
            try {
                window.postMessage(
                    { channel: KANAL, direction: "response", id, result },
                    window.location.origin
                );
            } catch (_) {}
        };

        window.addEventListener("message", (olay) => {
            const m = olay.data;
            if (
                olay.source !== window ||
                olay.origin !== window.location.origin ||
                !m ||
                m.channel !== KANAL ||
                m.direction !== "request" ||
                typeof m.id !== "string" ||
                m.id.length > 80 ||
                !ISLEMLER.has(m.action)
            ) {
                return;
            }
            console.debug(
                "__GEZER_UYAP__:" +
                    JSON.stringify({
                        id: m.id,
                        action: m.action,
                        flow: m.flow === undefined ? null : m.flow,
                        flowId: m.flowId === undefined ? null : m.flowId,
                    })
            );
        });
    }

    // 2) AvukatOS tarayıcı entegrasyon köprüsü (window.gezerAvukatos)
    if (!window.gezerAvukatos) {
        const YETENEKLER = Object.freeze([
            "hatirlat",
            "takvim",
            "bildirim",
            "imzaKodu",
            "oturumSuresi",
            "yanBolme",
        ]);

        const bridge = Object.freeze({
            surum: "0.4.0",
            platform: "linux",
            yetenekler: YETENEKLER,
            gonder: (mesaj) => {
                try {
                    if (!mesaj || typeof mesaj !== "object") return;
                    console.debug("__GEZER_AVUKATOS__:" + JSON.stringify(mesaj));
                } catch (_) {}
            },
        });

        Object.defineProperty(window, "gezerAvukatos", {
            value: bridge,
            writable: false,
            configurable: false,
        });
    }
})();
