use std::time::Duration;

pub const USER_AGENT: &str = "Mozilla/5.0 Halation/0.1";

pub struct HttpAnswer {
    pub data: Vec<u8>,
    pub code: u16,
    pub retry_after: Option<f64>,
}

// Fields stay public so tests can build answers without the network.

pub fn get(url: &str) -> Result<HttpAnswer, String> {
    let response = ureq::get(url)
        .set("User-Agent", USER_AGENT)
        .timeout(Duration::from_secs(15))
        .call();
    match response {
        Ok(ok) => read(ok),
        Err(ureq::Error::Status(_, response)) => read(response),
        Err(error) => Err(error.to_string()),
    }
}

fn read(response: ureq::Response) -> Result<HttpAnswer, String> {
    let code = response.status();
    let retry_after = response
        .header("Retry-After")
        .and_then(|value| value.parse().ok());
    let mut data = Vec::new();
    response
        .into_reader()
        .read_to_end(&mut data)
        .map_err(|error| error.to_string())?;
    Ok(HttpAnswer {
        data,
        code,
        retry_after,
    })
}

pub fn download(url: &str) -> Result<Vec<u8>, String> {
    if let Some(path) = file_path(url) {
        return std::fs::read(path).map_err(|error| error.to_string());
    }
    let answer = get(url)?;
    if answer.code != 200 {
        return Err(format!("bad answer {}", answer.code));
    }
    Ok(answer.data)
}

use std::io::Read;
use std::path::PathBuf;

pub fn file_path(url: &str) -> Option<PathBuf> {
    let rest = url.strip_prefix("file://")?;
    let rest = rest.strip_prefix("localhost").unwrap_or(rest);
    Some(PathBuf::from(percent_decode(rest)))
}

fn percent_decode(text: &str) -> String {
    let bytes = text.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'%' && i + 2 < bytes.len() {
            if let Ok(value) = u8::from_str_radix(std::str::from_utf8(&bytes[i + 1..i + 3]).unwrap_or(""), 16) {
                out.push(value);
                i += 3;
                continue;
            }
        }
        out.push(bytes[i]);
        i += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}
