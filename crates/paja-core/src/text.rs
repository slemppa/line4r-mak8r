use unicode_normalization::char::is_combining_mark;
use unicode_normalization::UnicodeNormalization;

use crate::models::{Result, StoreError};

/// Vertailumuoto: pienet kirjaimet, ei diakriittisiä merkkejä, leveysmuodot tavallisiksi
/// (NFKD). Vastaa Swiftin `localizedStandardContains`-vertailua riittävän tarkasti.
pub fn fold(text: &str) -> String {
    text.nfkd()
        .filter(|c| !is_combining_mark(*c))
        .flat_map(char::to_lowercase)
        .collect()
}

/// Ovatko tekstit samat kirjainkoosta, diakriiteistä ja leveydestä välittämättä.
pub fn same_text(a: &str, b: &str) -> bool {
    fold(a) == fold(b)
}

/// Sisältääkö `haystack` tekstin `needle` (taitettuna).
pub(crate) fn contains_folded(haystack: &str, folded_needle: &str) -> bool {
    fold(haystack).contains(folded_needle)
}

/// Trimmattu ei-tyhjä teksti tai virhe "`what` can’t be empty".
pub(crate) fn non_empty(value: &str, what: &str) -> Result<String> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return Err(StoreError::invalid(format!("{what} can’t be empty")));
    }
    Ok(trimmed.to_string())
}

/// Aktiviteettiin menevä lyhennelmä: ensimmäinen ei-tyhjä rivi, enintään `limit` merkkiä.
pub(crate) fn snippet(text: &str, limit: usize) -> String {
    let first = text
        .split('\n')
        .map(|l| l.trim_end_matches('\r'))
        .find(|l| !l.is_empty())
        .unwrap_or("");
    if first.chars().count() > limit {
        let cut: String = first.chars().take(limit - 1).collect();
        format!("{cut}…")
    } else {
        first.to_string()
    }
}

/// Onko teksti muotoa `YYYY-MM-DD` (pelkkä muoto, ei kalenteritarkistusta).
pub(crate) fn is_day_shaped(day: &str) -> bool {
    let b = day.as_bytes();
    b.len() == 10
        && b.iter().enumerate().all(|(i, c)| {
            if i == 4 || i == 7 {
                *c == b'-'
            } else {
                c.is_ascii_digit()
            }
        })
}

/// `YYYY-MM-DD`, joka on oikea kalenteripäivä.
pub(crate) fn validated_day(raw: &str, what: &str) -> Result<String> {
    let day = raw.trim();
    let valid = is_day_shaped(day) && chrono::NaiveDate::parse_from_str(day, "%Y-%m-%d").is_ok();
    if !valid {
        return Err(StoreError::invalid(format!(
            "{what} must be in the form YYYY-MM-DD: {raw}"
        )));
    }
    Ok(day.to_string())
}

/// Kokoelman lajittelu nimen mukaan taitettuna (Swiftin `localizedStandardCompare`).
pub(crate) fn compare_names(a: &str, b: &str) -> std::cmp::Ordering {
    fold(a).cmp(&fold(b)).then_with(|| a.cmp(b))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn folding() {
        assert!(same_text("Äijä", "aija"));
        assert!(same_text("ＳＩＳＵ", "sisu"));
        assert!(contains_folded("Pääkäyttäjä", &fold("KAYT")));
    }

    #[test]
    fn snippets() {
        assert_eq!(snippet("\n\nfirst\nsecond", 80), "first");
        assert_eq!(snippet(&"x".repeat(100), 10), format!("{}…", "x".repeat(9)));
    }

    #[test]
    fn days() {
        assert!(validated_day("2026-02-28", "Date").is_ok());
        assert!(validated_day("2026-02-30", "Date").is_err());
        assert!(validated_day("2026-2-3", "Date").is_err());
    }
}
