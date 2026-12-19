use rusqlite::{params, Connection};

use crate::models::{Actor, Area, Result, StoreError};
use crate::store::{log_activity, new_id, now_iso, query, query_one, Store};
use crate::text::non_empty;

impl Store {
    /// Luo alueen. Avain muutetaan isoiksi kirjaimiksi; 2–5 merkkiä, alkaa kirjaimella.
    pub fn create_area(
        &self,
        name: &str,
        key: &str,
        color: &str,
        icon: &str,
        actor: Actor,
    ) -> Result<Area> {
        let key = validated_area_key(key)?;
        let name = non_empty(name, "Area name")?;
        self.write(|db| {
            ensure_key_free(db, &key, None)?;
            let (id, now) = (new_id(), now_iso());
            let order: i64 = db.query_row("SELECT COALESCE(MAX(sortOrder), -1) + 1 FROM areas", [], |r| r.get(0))?;
            db.execute(
                "INSERT INTO areas (id, key, name, color, icon, sortOrder, issueCounter, createdAt, updatedAt)
                 VALUES (?, ?, ?, ?, ?, ?, 0, ?, ?)",
                params![id, key, name, color, icon, order, now, now],
            )?;
            log_activity(db, actor, "area", &id, &format!("created area {key}: {name}"))?;
            fetch_area(db, &id)
        })
    }

    /// Päivittää annetut kentät (`None` = ei muutosta).
    pub fn update_area(
        &self,
        id: &str,
        name: Option<&str>,
        key: Option<&str>,
        color: Option<&str>,
        icon: Option<&str>,
        actor: Actor,
    ) -> Result<Area> {
        let new_key = key.map(validated_area_key).transpose()?;
        let new_name = name.map(|n| non_empty(n, "Area name")).transpose()?;
        self.write(|db| {
            let mut area = fetch_area(db, id)?;
            let mut changes: Vec<String> = Vec::new();
            if let Some(new_key) = new_key.filter(|k| *k != area.key) {
                ensure_key_free(db, &new_key, Some(id))?;
                changes.push(format!("key: {} → {new_key}", area.key));
                area.key = new_key;
            }
            if let Some(new_name) = new_name.filter(|n| *n != area.name) {
                changes.push(format!("name: {} → {new_name}", area.name));
                area.name = new_name;
            }
            if let Some(color) = color.filter(|c| *c != area.color) {
                changes.push("color".into());
                area.color = color.to_string();
            }
            if let Some(icon) = icon.filter(|i| *i != area.icon) {
                changes.push(format!("icon: {icon}"));
                area.icon = icon.to_string();
            }
            if changes.is_empty() {
                return Ok(area);
            }
            area.updated_at = now_iso();
            db.execute(
                "UPDATE areas SET key = ?, name = ?, color = ?, icon = ?, updatedAt = ? WHERE id = ?",
                params![area.key, area.name, area.color, area.icon, area.updated_at, id],
            )?;
            log_activity(db, actor, "area", id, &changes.join(", "))?;
            Ok(area)
        })
    }

    /// Arkistoi alueen. Sen projektit ja issuet säilyvät kannassa.
    pub fn archive_area(&self, id: &str, actor: Actor) -> Result<()> {
        self.write(|db| {
            let area = fetch_area(db, id)?;
            if area.archived_at.is_some() {
                return Ok(());
            }
            let now = now_iso();
            db.execute(
                "UPDATE areas SET archivedAt = ?, updatedAt = ? WHERE id = ?",
                params![now, now, id],
            )?;
            log_activity(
                db,
                actor,
                "area",
                id,
                &format!("archived area {}", area.key),
            )
        })
    }

    /// Arkistoimattomat alueet järjestyksessä.
    pub fn areas(&self) -> Result<Vec<Area>> {
        self.read(|db| {
            query(
                db,
                "SELECT * FROM areas WHERE archivedAt IS NULL ORDER BY sortOrder, createdAt",
                [],
                Area::from_row,
            )
        })
    }

    /// Alue id:n perusteella (myös arkistoitu).
    pub fn area(&self, id: &str) -> Result<Area> {
        self.read(|db| fetch_area(db, id))
    }

    /// Alue avaimen perusteella, kirjainkoosta välittämättä.
    pub fn area_by_key(&self, key: &str) -> Result<Area> {
        let key = key.to_uppercase();
        self.read(|db| {
            query_one(
                db,
                "SELECT * FROM areas WHERE key = ?",
                [&key],
                Area::from_row,
            )?
            .ok_or_else(|| StoreError::not_found(format!("Area {key} not found")))
        })
    }
}

pub(crate) fn fetch_area(db: &Connection, id: &str) -> Result<Area> {
    query_one(db, "SELECT * FROM areas WHERE id = ?", [id], Area::from_row)?
        .ok_or_else(|| StoreError::not_found(format!("Area {id} not found")))
}

pub(crate) fn validated_area_key(raw: &str) -> Result<String> {
    let key = raw.trim().to_uppercase();
    let chars: Vec<char> = key.chars().collect();
    let valid = (2..=5).contains(&chars.len())
        && chars[0].is_ascii_uppercase()
        && chars[1..]
            .iter()
            .all(|c| c.is_ascii_uppercase() || c.is_ascii_digit());
    if !valid {
        return Err(StoreError::invalid(format!(
            "Area key must be 2–5 characters (A–Z, 0–9) and start with a letter: {raw}"
        )));
    }
    Ok(key)
}

fn ensure_key_free(db: &Connection, key: &str, except: Option<&str>) -> Result<()> {
    let ids = query(db, "SELECT id FROM areas WHERE key = ?", [key], |r| {
        r.get::<_, String>(0)
    })?;
    if ids.iter().any(|id| Some(id.as_str()) != except) {
        return Err(StoreError::invalid(format!(
            "An area with key {key} already exists"
        )));
    }
    Ok(())
}
