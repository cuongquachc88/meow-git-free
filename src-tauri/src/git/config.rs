use anyhow::{bail, Result};
use git2::{Config, ConfigLevel, Repository};
use serde::Serialize;

#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ConfigEntry {
    pub key: String,
    pub value: String,
}

fn open_scope(path: &str, scope: &str) -> Result<Config> {
    match scope {
        "local" => {
            let repo = Repository::open(path)?;
            Ok(repo.config()?.open_level(ConfigLevel::Local)?)
        }
        "global" => Ok(Config::open_default()?.open_level(ConfigLevel::Global)?),
        other => bail!("unknown config scope: {other}"),
    }
}

fn validate_key(key: &str) -> Result<&str> {
    let key = key.trim();
    if key.is_empty() || !key.contains('.') {
        bail!("config key must look like section.name (e.g. user.email)");
    }
    Ok(key)
}

pub fn list_config(path: &str, scope: &str) -> Result<Vec<ConfigEntry>> {
    let cfg = open_scope(path, scope)?;
    let mut out = Vec::new();
    let mut entries = cfg.entries(None)?;
    while let Some(entry) = entries.next() {
        let entry = entry?;
        if let (Some(key), Some(value)) = (entry.name(), entry.value()) {
            out.push(ConfigEntry { key: key.to_string(), value: value.to_string() });
        }
    }
    out.sort_by(|a, b| a.key.cmp(&b.key));
    Ok(out)
}

pub fn set_config(path: &str, scope: &str, key: &str, value: &str) -> Result<()> {
    let key = validate_key(key)?;
    open_scope(path, scope)?.set_str(key, value)?;
    Ok(())
}

pub fn unset_config(path: &str, scope: &str, key: &str) -> Result<()> {
    let key = validate_key(key)?;
    open_scope(path, scope)?.remove(key)?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tempfile::TempDir;

    #[test]
    fn local_config_set_list_unset() {
        let dir = TempDir::new().unwrap();
        let path = dir.path().to_str().unwrap();
        Repository::init(path).unwrap();

        set_config(path, "local", "user.email", "a@b.c").unwrap();
        let entries = list_config(path, "local").unwrap();
        assert!(entries.iter().any(|e| e.key == "user.email" && e.value == "a@b.c"));

        unset_config(path, "local", "user.email").unwrap();
        let entries = list_config(path, "local").unwrap();
        assert!(!entries.iter().any(|e| e.key == "user.email"));
    }

    #[test]
    fn rejects_bad_key_and_scope() {
        let dir = TempDir::new().unwrap();
        let path = dir.path().to_str().unwrap();
        Repository::init(path).unwrap();
        assert!(set_config(path, "local", "nodot", "x").is_err());
        assert!(list_config(path, "system").is_err());
    }
}
