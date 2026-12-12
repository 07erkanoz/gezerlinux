use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use url::{Url, form_urlencoded};

const AUTH: &str = "https://giris.turkiye.gov.tr/OAuth2AuthorizationServer/AuthorizationController";
const UYAP_CLIENT: &str = "27e1dfc0-8536-11e4-b4a9-0800200c9a66";
const UETS_CLIENT: &str = "3eb20db1-e7a9-441e-9535-9a4f6d0da604";
const MOBILE: &str = "https://mobilws.uyap.gov.tr/portaldmz/avukat.html";
const WEB: &str = "https://avukat.uyap.gov.tr/login.uyap";
const UETS: &str = "https://api.etebligat.gov.tr/v1/auth/_edevlet";
const PTT: &str = "https://ptt.etebligat.gov.tr";

#[derive(Clone, Copy, Deserialize, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum Profile {
    Mobil,
    Web,
    Uets,
}

impl Profile {
    fn redirect(self) -> &'static str {
        match self {
            Self::Mobil => MOBILE,
            Self::Web => WEB,
            Self::Uets => UETS,
        }
    }
}

#[derive(Deserialize)]
pub struct FlowRequest {
    flow_id: String,
    state: String,
    giris_url: String,
}

pub fn ping() -> Value {
    json!({
        "ok": true, "version": 1, "tarayici": "gezer", "surum": env!("CARGO_PKG_VERSION"),
        "profiller": [Profile::Mobil, Profile::Web, Profile::Uets],
        "yetenekler": ["odak", "yakalama", "hata-kodu", "uets"]
    })
}

fn valid_key(value: &str, min: usize, max: usize) -> bool {
    (min..=max).contains(&value.len())
        && value
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'_' || b == b'-')
}

fn parse_address(raw: &str) -> Option<Url> {
    let url = Url::parse(raw).ok()?;
    (url.scheme() == "https"
        && url.username().is_empty()
        && url.password().is_none()
        && url.fragment().is_none())
    .then_some(url)
}

fn single<'a>(
    params: &'a [(std::borrow::Cow<'_, str>, std::borrow::Cow<'_, str>)],
    key: &str,
) -> Option<&'a str> {
    let mut matching = params.iter().filter(|(name, _)| name == key);
    let value = matching.next()?.1.as_ref();
    matching.next().is_none().then_some(value)
}

pub fn validate(request: FlowRequest, expires: i64, now: i64) -> Result<Value, &'static str> {
    if !valid_key(&request.flow_id, 16, 128) {
        return Err("Geçersiz giriş akışı.");
    }
    if expires <= now || expires > now + 11 * 60 * 1000 {
        return Err("Girişin süresi dolmuş.");
    }
    let url = parse_address(&request.giris_url).ok_or("Geçersiz e-Devlet giriş adresi.")?;
    if &url[..url::Position::AfterPath] != AUTH {
        return Err("Geçersiz e-Devlet giriş adresi.");
    }
    let query: Vec<_> = url.query_pairs().collect();
    let (profile, client, scope, min_state, param_count) = match single(&query, "redirect_uri") {
        Some(MOBILE) => (
            Profile::Mobil,
            UYAP_CLIENT,
            "Kimlik-Dogrula;Ad-Soyad",
            32,
            6,
        ),
        Some(WEB) => (Profile::Web, UYAP_CLIENT, "Kimlik-Dogrula", 1, 6),
        Some(UETS) => (Profile::Uets, UETS_CLIENT, "Kimlik-Dogrula", 16, 5),
        _ => return Err("Tanınmayan dönüş adresi."),
    };
    let index = single(&query, "loginTypeIndex");
    let correct_login = match profile {
        Profile::Mobil => index == Some("1"),
        Profile::Web => matches!(index, Some("2" | "3")),
        Profile::Uets => index.is_none(),
    };
    if !valid_key(&request.state, min_state, 256)
        || !correct_login
        || query.len() != param_count
        || [
            ("client_id", client),
            ("response_type", "code"),
            ("scope", scope),
            ("state", request.state.as_str()),
        ]
        .iter()
        .any(|(key, value)| single(&query, key) != Some(value))
    {
        return Err("Giriş bilgileri uyuşmuyor.");
    }
    Ok(json!({
        "ok": true, "flow_id": request.flow_id, "state": request.state,
        "expires": expires, "loginUrl": url.as_str(), "profil": profile
    }))
}

pub fn callback(raw: &str, profile: Profile, state: &str) -> Option<Value> {
    let address = parse_address(raw)?;
    let expected = profile.redirect();
    let matches = match profile {
        Profile::Uets => address.origin().ascii_serialization() == PTT,
        _ => &address[..url::Position::AfterPath] == expected,
    };
    if !matches {
        return None;
    }
    let params: Vec<_> = address.query_pairs().collect();
    if single(&params, "state") != Some(state) {
        return None;
    }
    if let Profile::Uets = profile {
        return Some(json!({ "url": format!("uets:{state}") }));
    }
    if let Some(code) = single(&params, "code") {
        if !(8..=4096).contains(&code.len()) {
            return None;
        }
        let query = form_urlencoded::Serializer::new(String::new())
            .append_pair("code", code)
            .append_pair("state", state)
            .finish();
        return Some(json!({ "url": format!("{expected}?{query}") }));
    }
    if !params.iter().any(|(key, _)| key == "code")
        && single(&params, "error").is_some_and(|error| !error.is_empty())
    {
        return Some(json!({ "error": "e-Devlet girişi tamamlanmadı." }));
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn validates_web_and_routes_only_matching_callbacks() {
        let mut login = Url::parse(AUTH).unwrap();
        login.query_pairs_mut().extend_pairs([
            ("client_id", UYAP_CLIENT),
            ("redirect_uri", WEB),
            ("response_type", "code"),
            ("state", "0"),
            ("scope", "Kimlik-Dogrula"),
            ("loginTypeIndex", "2"),
        ]);
        let input = FlowRequest {
            flow_id: "fixture-flow-id-12345".into(),
            state: "0".into(),
            giris_url: login.to_string(),
        };
        assert_eq!(validate(input, 61_000, 1_000).unwrap()["profil"], "web");
        let raw = format!("{WEB}?code=local-example&state=0&other=drop");
        assert_eq!(
            callback(&raw, Profile::Web, "0").unwrap()["url"],
            format!("{WEB}?code=local-example&state=0")
        );
        assert!(callback(&raw, Profile::Web, "1").is_none());
        assert!(callback(&format!("{raw}&state=0"), Profile::Web, "0").is_none());
        assert!(callback(&raw, Profile::Mobil, "0").is_none());
        assert!(
            callback(
                &format!("{UETS}?state=fixture-state"),
                Profile::Uets,
                "fixture-state"
            )
            .is_none()
        );
        assert_eq!(
            callback(
                &format!("{PTT}/?state=fixture-state"),
                Profile::Uets,
                "fixture-state"
            )
            .unwrap()["url"],
            "uets:fixture-state"
        );
    }
}
