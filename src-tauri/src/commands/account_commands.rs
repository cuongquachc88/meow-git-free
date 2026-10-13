use crate::accounts::{keychain, Account, AuthType, ProviderKind};
use crate::accounts::providers::{github, gitlab};

#[tauri::command]
pub fn store_account_token(account_id: String, token: String) -> Result<(), String> {
    let token = token.trim();
    if token.is_empty() {
        return Err("Token is empty".into());
    }
    keychain::store_token(&account_id, token).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn get_account_token(account_id: String) -> Result<String, String> {
    let token = keychain::get_token(&account_id).map_err(|e| e.to_string())?;
    let token = token.trim();
    if token.is_empty() {
        return Err("Token is empty in keychain".into());
    }
    Ok(token.to_string())
}

#[tauri::command]
pub fn delete_account_token(account_id: String) -> Result<(), String> {
    keychain::delete_token(&account_id).map_err(|e| e.to_string())
}

#[tauri::command]
pub fn create_account(
    provider: String,
    username: String,
    auth_type: String,
    base_url: Option<String>,
) -> Result<Account, String> {
    let provider_kind = match provider.as_str() {
        "github" => ProviderKind::Github,
        "gitlab" => ProviderKind::Gitlab,
        "bitbucket" => ProviderKind::Bitbucket,
        "azure" => ProviderKind::Azure,
        "gitea" => ProviderKind::Gitea,
        _ => return Err(format!("Unknown provider: {}", provider)),
    };

    let at = match auth_type.as_str() {
        "oauth" => AuthType::OAuth,
        "pat" => AuthType::Pat,
        "ssh" => AuthType::Ssh,
        _ => return Err(format!("Unknown auth type: {}", auth_type)),
    };

    let mut account = Account::new(provider_kind, username, at);
    account.base_url = base_url;
    Ok(account)
}

/// Create an empty repository on the host; returns HTTPS clone URL.
///
/// `org` (GitHub) selects an organization to create under instead of the
/// personal account. `namespace_id` (GitLab) selects a group in the same way.
#[tauri::command]
pub async fn create_host_repository(
    provider: String,
    token: String,
    repo_name: String,
    base_url: Option<String>,
    private_repo: bool,
    org: Option<String>,
    namespace_id: Option<u64>,
) -> Result<String, String> {
    let name = repo_name.trim();
    if name.is_empty() {
        return Err("Repository name is required".into());
    }
    match provider.as_str() {
        "github" => {
            let repo = github::create_repo(
                &token,
                name,
                private_repo,
                base_url.as_deref(),
                org.as_deref(),
            )
            .await
            .map_err(|e| e.to_string())?;
            Ok(repo.clone_url)
        }
        "gitlab" => {
            let project =
                gitlab::create_project(&token, name, private_repo, base_url.as_deref(), namespace_id)
                    .await
                    .map_err(|e| e.to_string())?;
            Ok(project.http_url_to_repo)
        }
        other => Err(format!(
            "Creating repos on {other} is not supported yet. Create the repo on the website, then try again."
        )),
    }
}

/// List organizations (GitHub) or groups (GitLab) the account can create repos under.
#[tauri::command]
pub async fn list_host_organizations(
    provider: String,
    token: String,
    base_url: Option<String>,
) -> Result<Vec<HostOrganization>, String> {
    match provider.as_str() {
        "github" => {
            let orgs = github::list_orgs(&token, base_url.as_deref())
                .await
                .map_err(|e| e.to_string())?;
            Ok(orgs
                .into_iter()
                .map(|o| HostOrganization { id: o.login.clone(), name: o.login })
                .collect())
        }
        "gitlab" => {
            let groups = gitlab::list_groups(&token, base_url.as_deref())
                .await
                .map_err(|e| e.to_string())?;
            Ok(groups
                .into_iter()
                .map(|g| HostOrganization { id: g.id.to_string(), name: g.full_path })
                .collect())
        }
        _ => Ok(vec![]),
    }
}

#[derive(serde::Serialize)]
pub struct HostOrganization {
    pub id: String,
    pub name: String,
}

/// Probe repo access for a GitHub token so the UI can explain org/SSO failures.
#[tauri::command]
pub async fn check_repo_access(
    token: String,
    owner: String,
    repo: String,
    base_url: Option<String>,
) -> Result<github::RepoAccess, String> {
    github::check_repo_access(&token, &owner, &repo, base_url.as_deref())
        .await
        .map_err(|e| e.to_string())
}
