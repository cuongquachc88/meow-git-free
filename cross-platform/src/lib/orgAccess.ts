import { accounts as accountsIpc } from "../ipc/accounts";
import { git } from "../ipc/git";
import { resolveRemoteName } from "./remoteSync";

export class OrgAccessError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "OrgAccessError";
  }
}

export function parseGithubRemote(url: string): { owner: string; repo: string } | null {
  const m = url.trim().match(/github\.com[/:]([^/\s]+)\/([^/\s]+?)(?:\.git)?\/?$/i);
  return m ? { owner: m[1]!, repo: m[2]! } : null;
}

/** True when the remote lives under a different owner than the signed-in account (an org or someone else). */
export function isForeignOwner(owner: string, accountUsername: string): boolean {
  return owner.toLowerCase() !== accountUsername.toLowerCase();
}

/**
 * Called after git reports 404. Probes the GitHub API with the same token and returns an
 * error that names the real cause, or null when the repo genuinely doesn't exist for the
 * account's own namespace (so the "create repository" flow is still appropriate).
 */
export async function explainNotFound(
  repoPath: string,
  creds: { username: string; token: string } | null,
): Promise<OrgAccessError | null> {
  if (!creds) return null;
  let target: { owner: string; repo: string } | null = null;
  try {
    const remotes = await git.listRemotes(repoPath);
    const name = await resolveRemoteName(repoPath);
    const url = remotes.find((r) => r.name === name)?.url ?? "";
    target = parseGithubRemote(url);
  } catch {
    return null;
  }
  if (!target) return null;
  const { owner, repo } = target;

  let access;
  try {
    access = await accountsIpc.checkRepoAccess(creds.token, owner, repo);
  } catch {
    return null;
  }
  const slug = `${owner}/${repo}`;

  if (access.tokenLogin && access.tokenLogin.toLowerCase() !== creds.username.toLowerCase()) {
    return new OrgAccessError(
      `The token saved for "${creds.username}" in Meow Git actually belongs to GitHub user "${access.tokenLogin}", ` +
        `so ${slug} is not visible to it. Open Accounts and paste a token created while signed in as ${creds.username}.`,
    );
  }

  if (access.ssoUrl) {
    return new OrgAccessError(
      `${owner} requires SAML SSO. Authorize this token for the organization, then retry: ${access.ssoUrl}`,
    );
  }
  if (access.status === 200) {
    if (access.canPush === false) {
      return new OrgAccessError(
        `${slug} is visible to ${creds.username} but read-only. Ask an owner of ${owner} for write access.`,
      );
    }
    return new OrgAccessError(
      `${slug} exists and the token can read it, but git got a 404. Check the origin URL and that the token has the repo scope.`,
    );
  }
  if (access.status === 401) {
    return new OrgAccessError("GitHub rejected the token (401). It is expired or revoked — paste a new one in Accounts.");
  }
  if (access.status === 404 || access.status === 403) {
    if (!isForeignOwner(owner, creds.username)) return null;
    const scopeInfo = access.scopes ? ` Token scopes: ${access.scopes}.` : "";
    return new OrgAccessError(
      `${slug} was not found for ${creds.username}.${scopeInfo} For the ${owner} organization this usually means: ` +
        `(1) the token is not authorized for SAML SSO (GitHub → Settings → Tokens → Configure SSO), ` +
        `(2) ${creds.username} is not a member of ${owner} or lacks access to the repo, or ` +
        `(3) ${owner} restricts classic PATs (use an approved fine-grained token). ` +
        `Nothing was created.`,
    );
  }
  return null;
}
