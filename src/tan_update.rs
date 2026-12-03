// TAN! Suporte: atualizacao pelas releases do GitHub da TAN, no lugar de api.rustdesk.com.
//
// Cada release tem a tag `tan-vX.Y.Z` e os exes `TAN-Suporte-X.Y.Z.exe` (cliente) e
// `TAN-Suporte-Tecnico-X.Y.Z.exe`. A versao deste build vem de TAN_VERSAO (sem o `tan-v`).
use hbb_common::{
    bail,
    config::Config,
    get_version_number, log,
    proxy::{Proxy, ProxyScheme},
    ResultType,
};
use std::{collections::HashMap, time::Duration};

// Se o repositorio mudar de dono (ex.: transferido ao Natanaelgpi), trocar aqui: o download so
// e aceito de github.com/REPO_DONO/REPO_NOME (updater.rs).
pub const REPO_DONO: &str = "7RayNNer";
pub const REPO_NOME: &str = "TANSuporte";
const RELEASE_MAIS_NOVA: &str =
    "https://api.github.com/repos/7RayNNer/TANSuporte/releases/latest";
const PREFIXO_TAG: &str = "tan-v";

pub fn versao() -> &'static str {
    match option_env!("TAN_VERSAO") {
        Some(v) if !v.is_empty() => v,
        _ => "0.0.0",
    }
}

fn nome_exe() -> &'static str {
    if hbb_common::config::is_incoming_only() {
        "TAN-Suporte"
    } else {
        "TAN-Suporte-Tecnico"
    }
}

fn http_client() -> ResultType<reqwest::blocking::Client> {
    let mut builder = reqwest::blocking::Client::builder()
        .no_proxy()
        .use_rustls_tls()
        .timeout(Duration::from_secs(15));
    if let Some(conf) = Config::get_socks() {
        if let Ok(proxy) = Proxy::from_conf(&conf, None) {
            let proxy_setup = match &proxy.intercept {
                ProxyScheme::Http { host, .. } => reqwest::Proxy::all(format!("http://{}", host)),
                ProxyScheme::Https { host, .. } => reqwest::Proxy::all(format!("https://{}", host)),
                ProxyScheme::Socks5 { addr, .. } => reqwest::Proxy::all(format!("socks5://{}", addr)),
            };
            if let Ok(mut p) = proxy_setup {
                if let Some(auth) = proxy.intercept.maybe_auth() {
                    if !auth.username().is_empty() && !auth.password().is_empty() {
                        p = p.basic_auth(auth.username(), auth.password());
                    }
                }
                builder = builder.proxy(p);
            }
        }
    }
    Ok(builder.build()?)
}

fn set_update_url(url: String) {
    if let Ok(mut guard) = crate::common::SOFTWARE_UPDATE_URL.lock() {
        *guard = url;
    }
}

#[allow(unused_variables)]
fn push_update_event(url: &str, status: &str, error: &str) {
    #[cfg(feature = "flutter")]
    {
        let mut m = HashMap::new();
        m.insert("name", "check_software_update_finish");
        m.insert("url", url);
        m.insert("status", status);
        m.insert("error", error);
        if let Ok(data) = serde_json::to_string(&m) {
            let _ = crate::flutter::push_global_event(crate::flutter::APP_TYPE_MAIN, data);
        }
    }
}

fn verificar_remoto() -> ResultType<Option<String>> {
    let client = http_client()?;
    let resp = client
        .get(RELEASE_MAIS_NOVA)
        .header("User-Agent", "TAN-Suporte")
        .header("Accept", "application/vnd.github+json")
        .send()?;
    if !resp.status().is_success() {
        bail!("Servidor de atualização respondeu {}", resp.status());
    }
    let json: serde_json::Value = serde_json::from_slice(&resp.bytes()?)?;
    let tag = json["tag_name"].as_str().unwrap_or_default();
    let pagina = json["html_url"].as_str().unwrap_or_default();
    let Some(nova) = tag.strip_prefix(PREFIXO_TAG) else {
        bail!("tag inesperada: {}", tag);
    };
    let tem_nova = get_version_number(nova) > get_version_number(versao());
    log::info!("TAN update: atual {}, release {}", versao(), nova);
    if tem_nova {
        Ok(Some(pagina.to_owned()))
    } else {
        Ok(None)
    }
}

/// Consulta a release mais nova e grava em SOFTWARE_UPDATE_URL a pagina dela
/// (`.../releases/tag/tan-vX.Y.Z`), ou vazio se ja estiver em dia. Bloqueante.
pub fn verificar() -> ResultType<()> {
    if versao() == "0.0.0" {
        set_update_url(String::new());
        push_update_event("", "dev", "");
        log::info!("TAN update: skipped for dev build 0.0.0");
        return Ok(());
    }
    match verificar_remoto() {
        Ok(Some(pagina)) => {
            set_update_url(pagina.clone());
            push_update_event(&pagina, "available", "");
            Ok(())
        }
        Ok(None) => {
            set_update_url(String::new());
            push_update_event("", "up_to_date", "");
            Ok(())
        }
        Err(err) => {
            push_update_event("", "error", &err.to_string());
            Err(err)
        }
    }
}

/// Endereco do exe da release, a partir da pagina gravada por [`verificar`].
pub fn url_download(pagina: &str) -> Option<String> {
    let tag = pagina.rsplit('/').next()?;
    let nova = tag.strip_prefix(PREFIXO_TAG)?;
    Some(format!(
        "{}/{}-{}.exe",
        pagina.replace("/releases/tag/", "/releases/download/"),
        nome_exe(),
        nova
    ))
}
