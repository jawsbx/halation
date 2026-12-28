use regex::Regex;
use std::sync::OnceLock;
use unicode_normalization::UnicodeNormalization;

/// Drops extras such as "(Deluxe Edition)" and "- 2011 Remaster".
pub fn clean_album(title: &str) -> String {
    let extra = "deluxe|remaster|remastered|expanded|anniversary|edition|version|bonus|explicit|reissue|collector|- single|- ep";
    let brackets = Regex::new(&format!(r"(?i)\s*[\(\[][^\)\]]*({extra})[^\)\]]*[\)\]]")).unwrap();
    let dash = Regex::new(&format!(r"(?i)\s+-\s+([^-]*({extra})[^-]*|single|ep)$")).unwrap();
    let stripped = brackets.replace_all(title, "");
    let text = dash.replace(&stripped, "");
    let done = text.trim();
    if done.is_empty() {
        title.to_string()
    } else {
        done.to_string()
    }
}

pub fn plain(text: &str) -> String {
    let folded: String = text
        .nfkd()
        .filter(|c| !unicode_normalization::char::is_combining_mark(*c))
        .collect::<String>()
        .to_lowercase()
        .replace('&', "and")
        .replace('ø', "o")
        .replace('æ', "ae")
        .replace('œ', "oe")
        .replace('ł', "l")
        .replace('đ', "d")
        .replace('ß', "ss");
    let letters: String = folded.chars().filter(|c| c.is_alphanumeric()).collect();
    if letters.is_empty() {
        folded.trim().to_string()
    } else {
        letters
    }
}

pub fn extra_title() -> &'static Regex {
    static EXTRA: OnceLock<Regex> = OnceLock::new();
    EXTRA.get_or_init(|| {
        Regex::new(r"(?i)\b(feat|ft|featuring|with|prod|produced)\b|remaster|deluxe|version|edition|bonus|explicit|clean|\bmono\b|stereo|\bmix\b|\bedit\b|anniversary|soundtrack|^from\b|\b(19|20)\d\d\b|\bsingle\b").unwrap()
    })
}
