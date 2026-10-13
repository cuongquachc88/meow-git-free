use anyhow::Result;
use serde::{Deserialize, Serialize};

const GITHUB_API: &str = "https://api.github.com";

#[derive(Debug, Serialize, Deserialize)]
pub struct GithubUser {
    pub login: String,
    pub name: Option<String>,
    pub avatar_url: String,
    pub email: Option<String>,
}

pub async fn get_user(token: &str, base_url: Option<&str>) -> Result<GithubUser> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let client = reqwest::Client::new();
    let user = client
        .get(format!("{}/user", api_base))
        .header("Authorization", format!("token {}", token))
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await?
        .json::<GithubUser>()
        .await?;
    Ok(user)
}

#[derive(Debug, Serialize, Deserialize)]
pub struct GithubRepo {
    pub full_name: String,
    pub name: String,
    pub description: Option<String>,
    pub clone_url: String,
    pub ssh_url: String,
    pub private: bool,
    pub default_branch: String,
}

pub async fn create_repo(
    token: &str,
    name: &str,
    private: bool,
    base_url: Option<&str>,
    org: Option<&str>,
) -> Result<GithubRepo> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let client = reqwest::Client::new();
    let url = match org {
        Some(org) if !org.is_empty() => format!("{}/orgs/{}/repos", api_base, org),
        _ => format!("{}/user/repos", api_base),
    };
    let resp = client
        .post(url)
        .header("Authorization", format!("Bearer {}", token))
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", "meow-git/0.1")
        .json(&serde_json::json!({
            "name": name,
            "private": private,
            "auto_init": false,
        }))
        .send()
        .await?;
    if !resp.status().is_success() {
        let status = resp.status();
        let body = resp.text().await.unwrap_or_default();
        anyhow::bail!("GitHub API {}: {}", status, body);
    }
    Ok(resp.json::<GithubRepo>().await?)
}

#[derive(Debug, Serialize, Deserialize)]
pub struct GithubOrg {
    pub login: String,
    pub description: Option<String>,
}

pub async fn list_orgs(token: &str, base_url: Option<&str>) -> Result<Vec<GithubOrg>> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let client = reqwest::Client::new();
    let resp = client
        .get(format!("{}/user/orgs?per_page=100", api_base))
        .header("Authorization", format!("token {}", token))
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await?;
    if !resp.status().is_success() {
        let status = resp.status();
        let body = resp.text().await.unwrap_or_default();
        anyhow::bail!("GitHub API {}: {}", status, body);
    }
    Ok(resp.json::<Vec<GithubOrg>>().await?)
}

pub async fn list_repos(token: &str, base_url: Option<&str>) -> Result<Vec<GithubRepo>> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let client = reqwest::Client::new();
    let repos = client
        .get(format!("{}/user/repos?per_page=100&sort=pushed", api_base))
        .header("Authorization", format!("token {}", token))
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await?
        .json::<Vec<GithubRepo>>()
        .await?;
    Ok(repos)
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PullRequest {
    pub number: u64,
    pub title: String,
    pub state: String,
    pub html_url: String,
    pub body: Option<String>,
    pub head: PrRef,
    pub base: PrRef,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PrRef {
    #[serde(rename = "ref")]
    pub ref_name: String,
    pub sha: String,
}

pub async fn list_prs(token: &str, owner: &str, repo: &str, base_url: Option<&str>) -> Result<Vec<PullRequest>> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let client = reqwest::Client::new();
    let prs = client
        .get(format!("{}/repos/{}/{}/pulls?state=open&per_page=100", api_base, owner, repo))
        .header("Authorization", format!("token {}", token))
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await?
        .json::<Vec<PullRequest>>()
        .await?;
    Ok(prs)
}

/// Result of probing `GET /repos/{owner}/{repo}` with a token, used to explain
/// why git got a 404/403 (org SSO not authorized, no membership, repo missing).
#[derive(Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct RepoAccess {
    pub status: u16,
    pub can_push: Option<bool>,
    pub scopes: Option<String>,
    pub sso_url: Option<String>,
    /// GitHub login the token actually belongs to (`GET /user`), if it authenticates.
    pub token_login: Option<String>,
}

pub async fn check_repo_access(
    token: &str,
    owner: &str,
    repo: &str,
    base_url: Option<&str>,
) -> Result<RepoAccess> {
    let api_base = base_url.unwrap_or(GITHUB_API);
    let resp = reqwest::Client::new()
        .get(format!("{}/repos/{}/{}", api_base, owner, repo))
        .header("Authorization", format!("Bearer {}", token))
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await?;
    let status = resp.status().as_u16();
    let header = |name: &str| {
        resp.headers()
            .get(name)
            .and_then(|v| v.to_str().ok())
            .map(str::to_string)
    };
    let scopes = header("x-oauth-scopes");
    // `X-GitHub-SSO: required; url=https://github.com/orgs/<org>/sso?authorization_request=...`
    let sso_url = header("x-github-sso")
        .and_then(|v| v.split("url=").nth(1).map(|u| u.trim().to_string()));
    let can_push = if status == 200 {
        resp.json::<serde_json::Value>()
            .await
            .ok()
            .and_then(|v| v["permissions"]["push"].as_bool())
    } else {
        None
    };
    let token_login = match reqwest::Client::new()
        .get(format!("{}/user", api_base))
        .header("Authorization", format!("Bearer {}", token))
        .header("Accept", "application/vnd.github+json")
        .header("User-Agent", "meow-git/0.1")
        .send()
        .await
    {
        Ok(r) if r.status().is_success() => r
            .json::<serde_json::Value>()
            .await
            .ok()
            .and_then(|v| v["login"].as_str().map(str::to_string)),
        _ => None,
    };
    Ok(RepoAccess { status, can_push, scopes, sso_url, token_login })
}
