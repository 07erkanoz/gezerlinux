(() => {
    const ALLOWED = new Set([
        "https://avukatos.com.tr",
        "https://www.avukatos.com.tr",
        "http://localhost:5173",
        "http://127.0.0.1:5173",
    ]);
    if (!ALLOWED.has(window.location.origin)) return;

    const origin = window.location.origin;
    const notifications = /^https:\/\/(www\.)?avukatos\.com\.tr$/.test(origin);
    const documentId = crypto.randomUUID();
    const emit = console.info.bind(console);
    const send = (prefix, message) => emit(prefix + JSON.stringify({ ...message, documentId }));

    // 1) AvukatOS UYAP Bağlantısı yerleşik köprüsü (avukatos-uyap-v1)
    if (!window.__gezerUyapKoprusu) {
        window.__gezerUyapKoprusu = true;
        const KANAL = "avukatos-uyap-v1";
        const ISLEMLER = new Set(["ping", "start", "poll", "finish", "cancel", "focus"]);

        const isaretle = () => {
            document.documentElement.dataset.avukatosUyap = "0.4.0";
        };
        if (document.documentElement) {
            isaretle();
        } else {
            const observer = new MutationObserver(() => {
                if (!document.documentElement) return;
                observer.disconnect();
                isaretle();
            });
            observer.observe(document, { childList: true });
        }

        // Gezer QML tarafından cevap döndürmek için çağrılır
        window.__gezerUyapCevap = (alici, id, result) => {
            if (alici !== documentId) return;
            try {
                window.postMessage(
                    { channel: KANAL, direction: "response", id, result },
                    origin
                );
            } catch (_) {}
        };

        window.addEventListener("message", (olay) => {
            const m = olay.data;
            if (
                olay.source !== window ||
                olay.origin !== origin ||
                !m ||
                m.channel !== KANAL ||
                m.direction !== "request" ||
                typeof m.id !== "string" ||
                m.id.length > 80 ||
                !ISLEMLER.has(m.action)
            ) {
                return;
            }
            send("__GEZER_UYAP__:", {
                id: m.id,
                action: m.action,
                flow: m.flow,
                flowId: m.flowId,
            });
        });
    }

    // 2) AvukatOS tarayıcı entegrasyon köprüsü (window.gezerAvukatos)
    if (!window.gezerAvukatos) {
        const YETENEKLER = Object.freeze([
            "hatirlat",
            "takvim",
            "imzaKodu",
            "oturumSuresi",
            "yanBolme",
            ...(notifications ? ["bildirim"] : []),
        ]);

        const ISLEMLER = new Set([
            "hatirlat", "hatirlatmaSil", "takvimeEkle", "imzaKodu",
            "imzaBitti", "oturumSuresi", "yanBolmedeAc",
        ]);
        const bridge = Object.freeze({
            surum: "0.4.0",
            platform: "linux",
            yetenekler: YETENEKLER,
            gonder: (mesaj) => {
                try {
                    if (!mesaj) return;
                    if (notifications && (mesaj.t === "bildirimAbone" || mesaj.t === "bildirimIptal")) {
                        window.postMessage({ channel: "gezer-avukatos-notifications",
                            action: mesaj.t, key: mesaj.anahtar, endpoint: mesaj.uc }, origin);
                        return;
                    }
                    if (!ISLEMLER.has(mesaj.t)) return;
                    send("__GEZER_AVUKATOS__:", mesaj);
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
