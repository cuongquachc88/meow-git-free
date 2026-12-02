use super::remotes;
use anyhow::Result;
use git2::{Repository, RepositoryInitOptions};
use serde::{Deserialize, Serialize};
use std::path::Path;

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RepoInfo {
    pub path: String,
    pub name: String,
    pub head_branch: Option<String>,
    pub is_bare: bool,
    pub state: String,
}

pub fn open_repo(path: &str) -> Result<RepoInfo> {
    let repo = Repository::open(path)?;
    Ok(repo_to_info(&repo, path))
}

pub fn init_repo(path: &str, bare: bool) -> Result<RepoInfo> {
    let mut opts = RepositoryInitOptions::new();
    opts.bare(bare);
    let repo = Repository::init_opts(path, &opts)?;
    Ok(repo_to_info(&repo, path))
}

/// `creds` is `(username, token)` for HTTPS PAT auth; `None` uses SSH agent / system credential helper.
pub fn clone_repo(url: &str, path: &str, creds: Option<(&str, &str)>) -> Result<RepoInfo> {
    let mut callbacks = git2::RemoteCallbacks::new();
    match creds {
        Some((username, token)) => {
            let tok = token.trim().to_string();
            if tok.is_empty() {
                anyhow::bail!("token is empty");
            }
            callbacks.credentials(remotes::pat_credentials(
                url.to_string(),
                username.trim().to_string(),
                tok,
            ));
        }
        None => {
            callbacks.credentials(remotes::default_credentials);
        }
    }
    let mut fetch_opts = git2::FetchOptions::new();
    fetch_opts.remote_callbacks(callbacks);
    let repo = git2::build::RepoBuilder::new()
        .fetch_options(fetch_opts)
        .clone(url, Path::new(path))?;
    Ok(repo_to_info(&repo, path))
}

fn repo_to_info(repo: &Repository, path: &str) -> RepoInfo {
    let name = Path::new(path)
        .file_name()
        .and_then(|n| n.to_str())
        .unwrap_or("unknown")
        .to_string();

    let head_branch = repo
        .head()
        .ok()
        .and_then(|h| h.shorthand().map(|s| s.to_string()));

    let state = format!("{:?}", repo.state());

    RepoInfo {
        path: path.to_string(),
        name,
        head_branch,
        is_bare: repo.is_bare(),
        state,
    }
}
