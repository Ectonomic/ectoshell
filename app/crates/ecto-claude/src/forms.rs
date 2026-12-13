//! A form an MCP server asks the person to fill in.
//!
//! An MCP server can stop in the middle of a tool call and ask the person for something (the protocol calls it
//! "elicitation"). It sends a message and either a small form, described in a narrow part of JSON Schema (a flat
//! list of text, number, yes-or-no and pick-from-a-list fields), or an address to open in a browser. This module
//! reads that description into [`Field`]s a window can draw, and checks what the person filled in against it
//! before it is sent back.

use serde::Serialize;
use serde_json::{json, Map, Value};

/// What a field takes.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
#[serde(rename_all = "lowercase")]
pub enum FieldKind {
    #[default]
    Text,
    /// A number that may have a fraction.
    Number,
    /// A whole number.
    Integer,
    /// Yes or no.
    Check,
    /// One of the field's choices.
    Pick,
    /// Any of the field's choices.
    Many,
}

/// One thing a pick field can be set to.
#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct Pick {
    /// What is sent back.
    pub value: String,
    /// What the person reads. The value itself when the server gave no other name.
    pub title: String,
}

/// One field of a form.
#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct Field {
    /// The name its value is sent back under.
    pub name: String,
    /// What the person reads above it. The name when the server gave no title.
    pub title: String,
    pub description: String,
    pub kind: FieldKind,
    pub picks: Vec<Pick>,
    pub required: bool,
    /// What it starts as: text, a number, true or false, or a list of picked values. Null for nothing.
    pub start: Value,
    /// For text: "email", "uri", "date" or "date-time" when the server asked for one of those, else empty.
    pub format: String,
    /// The least and most a number may be, or the fewest and most characters or picks.
    pub least: Option<f64>,
    pub most: Option<f64>,
}

/// What is wrong with one field's value, in words for the person.
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct Problem {
    pub name: String,
    pub problem: String,
}

fn words(value: &Value, key: &str) -> String {
    value.get(key).and_then(Value::as_str).unwrap_or_default().to_string()
}

/// The choices in a list of `{const, title}` (the schema's `oneOf` or `anyOf`), or in a plain `enum` with the
/// older `enumNames` beside it.
fn picks(part: &Value) -> Option<Vec<Pick>> {
    for key in ["oneOf", "anyOf"] {
        if let Some(list) = part.get(key).and_then(Value::as_array) {
            let picks: Option<Vec<Pick>> = list
                .iter()
                .map(|one| {
                    let value = one.get("const")?.as_str()?.to_string();
                    let title = one.get("title").and_then(Value::as_str).unwrap_or(&value).to_string();
                    Some(Pick { value, title })
                })
                .collect();
            return picks.filter(|p| !p.is_empty());
        }
    }
    let values = part.get("enum")?.as_array()?;
    let names = part.get("enumNames").and_then(Value::as_array);
    let picks: Option<Vec<Pick>> = values
        .iter()
        .enumerate()
        .map(|(i, value)| {
            let value = value.as_str()?.to_string();
            let title = names.and_then(|n| n.get(i)).and_then(Value::as_str).unwrap_or(&value).to_string();
            Some(Pick { value, title })
        })
        .collect();
    picks.filter(|p| !p.is_empty())
}

/// Read a form's description. `None` when it holds anything outside the protocol's narrow set (a nested object,
/// a list of something other than choices), which the caller leaves to Claude Code's own dialog rather than draw
/// half of.
///
/// `order` is the fields' names in the order the server wrote them (see [`written_order`]); the fields come back
/// in that order, with any name it lacks after the rest.
pub fn fields(schema: &Value, order: &[String]) -> Option<Vec<Field>> {
    let properties = schema.get("properties")?.as_object()?;
    let required: Vec<&str> = schema.get("required").and_then(Value::as_array).map(|l| l.iter().filter_map(Value::as_str).collect()).unwrap_or_default();
    let mut out = Vec::new();
    for (name, part) in properties {
        let number = |key: &str| part.get(key).and_then(Value::as_f64);
        let mut field = Field {
            name: name.clone(),
            title: part.get("title").and_then(Value::as_str).unwrap_or(name).to_string(),
            description: words(part, "description"),
            required: required.contains(&name.as_str()),
            start: part.get("default").cloned().unwrap_or(Value::Null),
            ..Field::default()
        };
        match part.get("type").and_then(Value::as_str)? {
            "string" => {
                if let Some(choices) = picks(part) {
                    field.kind = FieldKind::Pick;
                    field.picks = choices;
                } else if part.get("enum").is_some() || part.get("oneOf").is_some() {
                    return None;
                } else {
                    field.kind = FieldKind::Text;
                    field.format = words(part, "format");
                    field.least = number("minLength");
                    field.most = number("maxLength");
                }
            }
            kind @ ("number" | "integer") => {
                field.kind = if kind == "integer" { FieldKind::Integer } else { FieldKind::Number };
                field.least = number("minimum");
                field.most = number("maximum");
            }
            "boolean" => field.kind = FieldKind::Check,
            "array" => {
                field.kind = FieldKind::Many;
                field.picks = picks(part.get("items")?)?;
                field.least = number("minItems");
                field.most = number("maxItems");
            }
            _ => return None,
        }
        out.push(field);
    }
    out.sort_by_key(|field| order.iter().position(|name| *name == field.name).unwrap_or(usize::MAX));
    (!out.is_empty()).then_some(out)
}

/// The names inside the object found by following `path` from the top of a JSON text, in the order they were
/// written. The JSON reader this crate uses keeps an object's names sorted, and a form's fields must show in the
/// server's order, so the order is read from the text itself. Empty when the path leads nowhere.
pub fn written_order(json: &str, path: &[&str]) -> Vec<String> {
    let mut scan = Scan { text: json, at: 0 };
    scan.names_at(path).unwrap_or_default()
}

/// A reader that walks a JSON text only far enough to tell where each value ends.
struct Scan<'a> {
    text: &'a str,
    at: usize,
}

impl Scan<'_> {
    fn peek(&mut self) -> Option<u8> {
        let bytes = self.text.as_bytes();
        while bytes.get(self.at).is_some_and(|b| b.is_ascii_whitespace()) {
            self.at += 1;
        }
        bytes.get(self.at).copied()
    }

    /// The string that starts here.
    fn string(&mut self) -> Option<String> {
        let bytes = self.text.as_bytes();
        let start = self.at;
        self.at += 1;
        loop {
            match *bytes.get(self.at)? {
                b'\\' => self.at += 2,
                b'"' => break,
                _ => self.at += 1,
            }
        }
        self.at += 1;
        serde_json::from_str(self.text.get(start..self.at)?).ok()
    }

    /// Step over the value that starts here, whatever it is.
    fn skip(&mut self) -> Option<()> {
        match self.peek()? {
            b'"' => drop(self.string()?),
            b'{' => drop(self.names(&[])?),
            b'[' => {
                self.at += 1;
                loop {
                    match self.peek()? {
                        b']' => break,
                        b',' => self.at += 1,
                        _ => self.skip()?,
                    }
                }
                self.at += 1;
            }
            _ => {
                let bytes = self.text.as_bytes();
                while bytes.get(self.at).is_some_and(|b| !b.is_ascii_whitespace() && !b",]}".contains(b)) {
                    self.at += 1;
                }
            }
        }
        Some(())
    }

    fn names_at(&mut self, path: &[&str]) -> Option<Vec<String>> {
        (self.peek()? == b'{').then_some(())?;
        self.names(path)
    }

    /// Read the object that starts here. With an empty `path`, its own names; otherwise the names of the object
    /// the path leads to inside it.
    fn names(&mut self, path: &[&str]) -> Option<Vec<String>> {
        self.at += 1;
        let mut own = Vec::new();
        let mut found = None;
        loop {
            match self.peek()? {
                b'}' => break,
                b',' => self.at += 1,
                b'"' => {
                    let name = self.string()?;
                    (self.peek()? == b':').then_some(())?;
                    self.at += 1;
                    match path.split_first() {
                        Some((first, rest)) if name == *first && found.is_none() => found = Some(self.names_at(rest).unwrap_or_default()),
                        _ => self.skip()?,
                    }
                    own.push(name);
                }
                _ => return None,
            }
        }
        self.at += 1;
        if path.is_empty() { Some(own) } else { found }
    }
}

fn whole(number: f64) -> String {
    if number.fract() == 0.0 { format!("{number:.0}") } else { number.to_string() }
}

fn looks_like(format: &str, text: &str) -> bool {
    let digits = |part: &str, count: usize| part.len() == count && part.bytes().all(|b| b.is_ascii_digit());
    let date = |text: &str| {
        let parts: Vec<&str> = text.split('-').collect();
        parts.len() == 3 && digits(parts[0], 4) && digits(parts[1], 2) && digits(parts[2], 2)
    };
    match format {
        "email" => {
            let mut sides = text.splitn(2, '@');
            let (name, host) = (sides.next().unwrap_or(""), sides.next().unwrap_or(""));
            !name.is_empty() && host.contains('.') && !host.starts_with('.') && !host.ends_with('.') && !text.contains(char::is_whitespace)
        }
        "uri" => text.split_once(':').is_some_and(|(scheme, rest)| {
            !rest.is_empty() && scheme.chars().next().is_some_and(|c| c.is_ascii_alphabetic()) && scheme.chars().all(|c| c.is_ascii_alphanumeric() || "+-.".contains(c))
        }),
        "date" => date(text),
        "date-time" => text.split_once(['T', 't']).is_some_and(|(day, time)| date(day) && time.len() >= 8 && digits(&time[..2], 2) && time.as_bytes()[2] == b':'),
        _ => true,
    }
}

/// Check what the person filled in (an object: each field's name to text, a number, true or false, or a list of
/// picked values) and make it into what is sent back. A field left empty is left out, unless it is required,
/// which is a [`Problem`]. Numbers typed as text are read as numbers.
pub fn filled(fields: &[Field], values: &Value) -> Result<Value, Vec<Problem>> {
    let mut content = Map::new();
    let mut problems = Vec::new();
    for field in fields {
        let mut wrong = |problem: String| problems.push(Problem { name: field.name.clone(), problem });
        let value = values.get(&field.name).cloned().unwrap_or(Value::Null);
        let empty = match &value {
            Value::Null => true,
            Value::String(text) => text.trim().is_empty(),
            Value::Array(list) => list.is_empty(),
            _ => false,
        };
        if empty && field.kind != FieldKind::Check {
            if field.required {
                wrong("This one is needed.".into());
            }
            continue;
        }
        match field.kind {
            FieldKind::Text => {
                let text = value.as_str().unwrap_or_default().to_string();
                let length = text.chars().count() as f64;
                if field.least.is_some_and(|least| length < least) {
                    wrong(format!("At least {} characters.", whole(field.least.unwrap())));
                } else if field.most.is_some_and(|most| length > most) {
                    wrong(format!("At most {} characters.", whole(field.most.unwrap())));
                } else if !looks_like(&field.format, text.trim()) {
                    wrong(match field.format.as_str() {
                        "email" => "This is not an email address.".into(),
                        "uri" => "This is not a web address.".into(),
                        "date" => "A date is written like 2026-11-16.".into(),
                        _ => "A date and time is written like 2026-11-16T09:30:00Z.".into(),
                    });
                } else {
                    content.insert(field.name.clone(), Value::String(text));
                }
            }
            FieldKind::Number | FieldKind::Integer => {
                let number = match &value {
                    Value::Number(n) => n.as_f64(),
                    Value::String(text) => text.trim().parse::<f64>().ok().filter(|n| n.is_finite()),
                    _ => None,
                };
                match number {
                    None => wrong("This is not a number.".into()),
                    Some(n) if field.kind == FieldKind::Integer && n.fract() != 0.0 => wrong("A whole number, with no fraction.".into()),
                    Some(n) if field.least.is_some_and(|least| n < least) => wrong(format!("No less than {}.", whole(field.least.unwrap()))),
                    Some(n) if field.most.is_some_and(|most| n > most) => wrong(format!("No more than {}.", whole(field.most.unwrap()))),
                    Some(n) if field.kind == FieldKind::Integer => {
                        content.insert(field.name.clone(), json!(n as i64));
                    }
                    Some(n) => {
                        content.insert(field.name.clone(), json!(n));
                    }
                }
            }
            FieldKind::Check => {
                content.insert(field.name.clone(), Value::Bool(value.as_bool().unwrap_or(false)));
            }
            FieldKind::Pick => match value.as_str().filter(|v| field.picks.iter().any(|p| p.value == *v)) {
                Some(picked) => {
                    content.insert(field.name.clone(), Value::String(picked.to_string()));
                }
                None => wrong("Pick one of these.".into()),
            },
            FieldKind::Many => {
                let picked: Vec<&str> = value.as_array().map(|l| l.iter().filter_map(Value::as_str).collect()).unwrap_or_default();
                let count = picked.len() as f64;
                if picked.iter().any(|v| !field.picks.iter().any(|p| p.value == *v)) {
                    wrong("Pick from these.".into());
                } else if field.least.is_some_and(|least| count < least) {
                    wrong(format!("Pick at least {}.", whole(field.least.unwrap())));
                } else if field.most.is_some_and(|most| count > most) {
                    wrong(format!("Pick at most {}.", whole(field.most.unwrap())));
                } else {
                    content.insert(field.name.clone(), json!(picked));
                }
            }
        }
    }
    if problems.is_empty() { Ok(Value::Object(content)) } else { Err(problems) }
}

/// The parts of a web address the person should look at before opening it: the site it leads to, and whether
/// that site's name is written in a way that can pass for another (an encoded name, or a sign-in name before it).
/// `None` when the address is not a plain `https` or `http` one, which is never offered to open.
pub fn site(address: &str) -> Option<(String, bool)> {
    let rest = address.strip_prefix("https://").or_else(|| address.strip_prefix("http://"))?;
    let authority = rest.split(['/', '?', '#']).next()?;
    let with_name = authority.contains('@');
    let host = authority.rsplit('@').next()?;
    let host = if host.starts_with('[') { host.split(']').next().map(|h| format!("{h}]"))? } else { host.split(':').next()?.to_string() };
    if host.is_empty() || address.chars().any(|c| c.is_whitespace() || c.is_control()) {
        return None;
    }
    let odd = with_name || !host.is_ascii() || host.to_ascii_lowercase().split('.').any(|label| label.starts_with("xn--"));
    Some((host, odd))
}
