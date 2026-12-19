use std::collections::HashMap;

use crate::models::Project;

/// Projektin briefin jäsennys. Osiot tunnistetaan `## `-otsikoista; vertailu tehdään
/// trimmattuna ja kirjainkoosta välittämättä. Vanhat suomenkieliset otsikot (esim. "Ongelma")
/// tunnistetaan samoiksi osioiksi kuin englanninkieliset. Tuntemattomat otsikot ohitetaan.
pub struct Brief;

impl Brief {
    /// Briefin tiivistelmän enimmäispituus merkkeinä.
    pub const SUMMARY_LIMIT: usize = 600;

    pub fn sections() -> &'static [&'static str] {
        Project::BRIEF_SECTIONS
    }

    /// Vakio-osion nimi → sisältö (trimmattu). Mukana vain tunnetut osiot, jotka briefissä
    /// esiintyvät. Jos sama osio esiintyy useasti, sisällöt yhdistetään tyhjällä rivillä.
    pub fn parse(md: &str) -> HashMap<&'static str, String> {
        let mut canonical: HashMap<String, &'static str> = HashMap::new();
        for s in Project::BRIEF_SECTIONS {
            canonical.entry(s.to_lowercase()).or_insert(s);
        }
        for (fi, en) in Project::LEGACY_BRIEF_SECTIONS {
            canonical.entry(fi.to_lowercase()).or_insert(en);
        }
        let mut lines: HashMap<&'static str, Vec<&str>> = HashMap::new();
        let mut order: Vec<&'static str> = Vec::new();
        let mut current: Option<&'static str> = None;
        let mut in_fence = false;

        for raw in md.split('\n') {
            let line = raw.strip_suffix('\r').unwrap_or(raw);
            if line.trim().starts_with("```") {
                in_fence = !in_fence;
            }
            if !in_fence {
                if let Some(title) = line.strip_prefix("## ") {
                    current = canonical.get(&title.trim().to_lowercase()).copied();
                    if let Some(name) = current {
                        match lines.get_mut(name) {
                            Some(existing) => existing.push(""),
                            None => {
                                order.push(name);
                                lines.insert(name, Vec::new());
                            }
                        }
                    }
                    continue;
                }
            }
            if let Some(name) = current {
                lines.get_mut(name).expect("osio on lisätty").push(line);
            }
        }

        order
            .into_iter()
            .map(|name| {
                (
                    name,
                    lines
                        .get(name)
                        .map(|l| l.join("\n"))
                        .unwrap_or_default()
                        .trim()
                        .to_string(),
                )
            })
            .collect()
    }

    /// Montako seitsemästä vakio-osiosta on täytetty (pelkkä whitespace ei lasketa).
    pub fn readiness(md: &str) -> (usize, usize) {
        let parsed = Self::parse(md);
        let filled = Project::BRIEF_SECTIONS
            .iter()
            .filter(|s| parsed.get(*s).is_some_and(|t| !t.is_empty()))
            .count();
        (filled, Project::BRIEF_SECTIONS.len())
    }

    /// Lyhyt tiivistelmä: Problem- ja Done when -osiot, enintään 600 merkkiä.
    pub fn summary(md: &str) -> String {
        let parsed = Self::parse(md);
        let parts: Vec<String> = ["Problem", "Done when"]
            .iter()
            .filter_map(|name| {
                parsed
                    .get(name)
                    .filter(|t| !t.is_empty())
                    .map(|t| format!("{name}: {t}"))
            })
            .collect();
        let full = parts.join("\n\n");
        if full.chars().count() <= Self::SUMMARY_LIMIT {
            return full;
        }
        let cut: String = full.chars().take(Self::SUMMARY_LIMIT - 1).collect();
        format!("{}…", cut.trim())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn template_is_empty() {
        assert_eq!(Brief::readiness(&Project::brief_template()), (0, 7));
    }

    #[test]
    fn parses_sections_and_legacy_titles() {
        let md = "## Problem\nSlow\n\n## Ongelma\nAlso\n## Unknown\nskip\n## Done when\r\n- fast\r\n```\n## Scope\n```\n";
        let parsed = Brief::parse(md);
        assert_eq!(parsed["Problem"], "Slow\n\n\nAlso");
        assert_eq!(parsed["Done when"], "- fast\n```\n## Scope\n```");
        assert!(!parsed.contains_key("Scope"));
        assert_eq!(Brief::readiness(md), (2, 7));
        assert!(Brief::summary(md).starts_with("Problem: Slow"));
    }

    #[test]
    fn summary_is_truncated() {
        let md = format!("## Problem\n{}", "a".repeat(700));
        let summary = Brief::summary(&md);
        assert_eq!(summary.chars().count(), 600);
        assert!(summary.ends_with('…'));
    }
}
