(() => {
    const ALLOWED = new Set([
        "https://avukatos.com.tr",
        "https://www.avukatos.com.tr",
        "http://localhost:5173",
        "http://127.0.0.1:5173",
    ]);
    if (!ALLOWED.has(window.location.origin)) return;
    if (window.gezerAvukatos) return;

    const YETENEKLER = Object.freeze([
        "hatirlat",
        "takvim",
        "bildirim",
        "imzaKodu",
        "oturumSuresi",
        "yanBolme",
    ]);

    const bridge = Object.freeze({
        surum: "0.3.0",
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
})();
