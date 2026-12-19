//! Muutoslokin rivit näyttöä varten englanniksi.
//!
//! Uudet rivit kirjoitetaan englanniksi. Vanhat suomenkieliset rivit jäävät kantaan ennalleen,
//! ja ne käännetään vasta näyttöhetkellä tunnettujen muotojen perusteella. Tuntematon muoto
//! näytetään sellaisenaan, joten kääntäminen ei voi hukata tietoa.

use std::sync::LazyLock;

use regex::Regex;

static ISSUE_UPDATE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^([A-Z][A-Z0-9]*-\d+): (.*)$").unwrap());
static PROJECT_CREATED: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^loi projektin (.+) alueeseen ([A-Z][A-Z0-9]*)$").unwrap());
static BRIEF_UPDATED: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^päivitti projektin (.+) briefin$").unwrap());

pub fn english_summary(summary: &str, entity_type: &str) -> String {
    match entity_type {
        "issue" => issue(summary),
        "project" => project(summary),
        "area" => replacing_prefix("loi alueen ", "created area ", summary)
            .unwrap_or_else(|| segments(summary)),
        "brief" => brief(summary),
        "comment" => comment(summary),
        "label" => replacing_prefix("loi labelin ", "created label ", summary)
            .unwrap_or_else(|| summary.into()),
        "cycle" => replacing_prefix("loi cyclen ", "created cycle ", summary)
            .unwrap_or_else(|| summary.into()),
        "doc" => doc(summary),
        _ => summary.to_string(),
    }
}

fn issue(s: &str) -> String {
    if let Some(t) = replacing_prefix("loi issuen ", "created issue ", s) {
        return t;
    }
    if let Some(t) = replacing_prefix("arkistoi issuen ", "archived issue ", s) {
        return t;
    }
    // Vanhan Node-version (Line4r) rivit, jotka tuotiin kerran.
    if let Some(rest) = s.strip_prefix("muutti tilan: ") {
        let parts: Vec<&str> = rest
            .split(" → ")
            .map(|p| legacy_status(p).unwrap_or(p))
            .collect();
        return format!("changed status: {}", parts.join(" → "));
    }
    if let Some(rest) = s.strip_prefix("muutti prioriteetin: ") {
        return format!(
            "changed priority: {}",
            legacy_priority(rest).unwrap_or(rest)
        );
    }
    if let Some(t) = replacing_prefix("siirsi projektiin ", "moved to project ", s) {
        return t;
    }
    if s == "muutos" {
        return "change".into();
    }
    if let Some(c) = ISSUE_UPDATE.captures(s) {
        return format!("{}: {}", &c[1], segments(&c[2]));
    }
    s.to_string()
}

fn project(s: &str) -> String {
    if let Some(c) = PROJECT_CREATED.captures(s) {
        return format!("created project {} in area {}", &c[1], &c[2]);
    }
    segments(s)
}

fn brief(s: &str) -> String {
    match BRIEF_UPDATED.captures(s) {
        Some(c) => format!("updated the brief of project {}", &c[1]),
        None => s.to_string(),
    }
}

fn comment(s: &str) -> String {
    let Some(head) = replacing_prefix("kommentoi projektia ", "commented on project ", s)
        .or_else(|| replacing_prefix("kommentoi ", "commented on ", s))
    else {
        return s.to_string();
    };
    for (fi, en) in [
        (" (päätös): ", " (decision): "),
        (" (edistyminen): ", " (progress): "),
    ] {
        if head.contains(fi) {
            return head.replacen(fi, en, 1);
        }
    }
    head
}

fn doc(s: &str) -> String {
    let Some(t) = replacing_prefix("päivitti dokumentin ", "updated document ", s)
        .or_else(|| replacing_prefix("loi dokumentin ", "created document ", s))
    else {
        return s.to_string();
    };
    match t.strip_suffix(" (nimetön)") {
        Some(base) => format!("{base} (untitled)"),
        None => t,
    }
}

/// Pilkulla erotettu muutoslista, esim. "tila: Todo → Done, järjestys". Vain tunnetulla avaimella
/// alkavat osat käännetään; muut jäävät ennalleen.
fn segments(s: &str) -> String {
    const EXACT: &[(&str, &str)] = &[
        ("kuvaus muutettu", "description changed"),
        ("labelit muutettu", "labels changed"),
        ("järjestys", "order"),
        ("väri", "color"),
    ];
    const KEYED: &[(&str, &str)] = &[
        ("otsikko: ", "title: "),
        ("tila: ", "status: "),
        ("prioriteetti: ", "priority: "),
        ("projekti: ", "project: "),
        ("yläissue: ", "parent: "),
        ("eräpäivä: ", "due date: "),
        ("tavoitepäivä: ", "target date: "),
        ("nimi: ", "name: "),
        ("tunnus: ", "key: "),
        ("ikoni: ", "icon: "),
    ];
    s.split(", ")
        .map(|part| {
            if let Some((_, en)) = EXACT.iter().find(|(fi, _)| *fi == part) {
                return en.to_string();
            }
            for (fi, en) in KEYED {
                if let Some(rest) = part.strip_prefix(fi) {
                    let rest = if *en == "priority: " {
                        rest.replace("Ei prioriteettia", "No priority")
                    } else {
                        rest.into()
                    };
                    return format!("{en}{rest}");
                }
            }
            part.to_string()
        })
        .collect::<Vec<_>>()
        .join(", ")
}

fn legacy_status(s: &str) -> Option<&'static str> {
    Some(match s {
        "Tehtävä" => "Todo",
        "Työn alla" => "In Progress",
        "Tarkistuksessa" => "In Review",
        "Valmis" => "Done",
        "Peruttu" => "Canceled",
        _ => return None,
    })
}

fn legacy_priority(s: &str) -> Option<&'static str> {
    Some(match s {
        "Ei prioriteettia" => "No priority",
        "Kiireellinen" => "Urgent",
        "Korkea" => "High",
        "Keskitaso" => "Medium",
        "Matala" => "Low",
        _ => return None,
    })
}

fn replacing_prefix(prefix: &str, replacement: &str, s: &str) -> Option<String> {
    s.strip_prefix(prefix)
        .map(|rest| format!("{replacement}{rest}"))
}

#[cfg(test)]
mod tests {
    use super::english_summary as en;

    #[test]
    fn translates_legacy_rows() {
        assert_eq!(
            en("loi issuen SISU-1: Testi", "issue"),
            "created issue SISU-1: Testi"
        );
        assert_eq!(
            en("SISU-2: tila: Todo → Done, labelit muutettu", "issue"),
            "SISU-2: status: Todo → Done, labels changed"
        );
        assert_eq!(
            en("muutti tilan: Tehtävä → Valmis", "issue"),
            "changed status: Todo → Done"
        );
        assert_eq!(
            en("loi projektin Uusi sivu alueeseen YT", "project"),
            "created project Uusi sivu in area YT"
        );
        assert_eq!(
            en("kommentoi SISU-3 (päätös): ok", "comment"),
            "commented on SISU-3 (decision): ok"
        );
        assert_eq!(
            en("loi dokumentin (nimetön)", "doc"),
            "created document (untitled)"
        );
        assert_eq!(
            en("SISU-2: prioriteetti: Ei prioriteettia → High", "issue"),
            "SISU-2: priority: No priority → High"
        );
    }

    #[test]
    fn english_rows_pass_through() {
        for (s, t) in [
            ("created issue SISU-1: x", "issue"),
            ("updated the brief of project X", "brief"),
        ] {
            assert_eq!(en(s, t), s);
        }
    }
}
