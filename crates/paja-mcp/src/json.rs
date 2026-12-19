use serde_json::{Map, Value};

/// Tiivis JSON-teksti yhdellä rivillä, avaimet aakkosjärjestyksessä riippumatta siitä,
/// säilyttääkö `serde_json` lisäysjärjestyksen.
pub fn serialize(value: &Value) -> String {
    let mut out = String::new();
    write(value, &mut out);
    out
}

fn write(value: &Value, out: &mut String) {
    match value {
        Value::Array(items) => {
            out.push('[');
            for (i, item) in items.iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                write(item, out);
            }
            out.push(']');
        }
        Value::Object(map) => {
            out.push('{');
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort();
            for (i, key) in keys.into_iter().enumerate() {
                if i > 0 {
                    out.push(',');
                }
                out.push_str(&Value::String(key.clone()).to_string());
                out.push(':');
                write(&map[key], out);
            }
            out.push('}');
        }
        scalar => out.push_str(&scalar.to_string()),
    }
}

/// Objekti ilman `None`-kenttiä.
pub fn obj<const N: usize>(fields: [(&str, Option<Value>); N]) -> Value {
    let mut map = Map::new();
    for (key, value) in fields {
        if let Some(value) = value {
            map.insert(key.to_string(), value);
        }
    }
    Value::Object(map)
}

pub fn s(text: impl Into<String>) -> Option<Value> {
    Some(Value::String(text.into()))
}

pub fn opt_s(text: Option<impl Into<String>>) -> Option<Value> {
    text.map(|t| Value::String(t.into()))
}

pub fn non_empty(text: &str) -> Option<Value> {
    (!text.is_empty()).then(|| Value::String(text.to_string()))
}

pub fn i(number: i64) -> Option<Value> {
    Some(Value::from(number))
}

/// Kokonaisluku JSON-arvosta: luku, kokonainen liukuluku tai numeroteksti.
pub fn int_value(value: &Value) -> Option<i64> {
    match value {
        Value::Number(n) => n.as_i64().or_else(|| {
            n.as_f64()
                .filter(|f| f.fract() == 0.0 && f.abs() < 1e15)
                .map(|f| f as i64)
        }),
        Value::String(text) => text.trim().parse().ok(),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    #[test]
    fn sorted_and_compact() {
        let v = json!({"b": 1, "a": [true, null, "x\n"], "c": {"z": 1.5, "y": "ä"}});
        assert_eq!(
            serialize(&v),
            r#"{"a":[true,null,"x\n"],"b":1,"c":{"y":"ä","z":1.5}}"#
        );
    }

    #[test]
    fn ints() {
        assert_eq!(int_value(&json!(3.0)), Some(3));
        assert_eq!(int_value(&json!("4")), Some(4));
        assert_eq!(int_value(&json!(2.5)), None);
    }
}
