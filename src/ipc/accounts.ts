import { invoke } from "@tauri-apps/api/core";
import type { Account } from "../types/accounts";

const tokenArgs = (accountId: string) => ({ accountId, account_id: accountId });

export interface HostOrganization {
  id: string;
  name: string;
}

export interface RepoAccess {
  status: number;
  canPush: boolean | null;
  scopes: string | null;
  ssoUrl: string | null;
  tokenLogin: string | null;
}

export const accounts = {
  checkRepoAccess: (token: string, owner: string, repo: string, baseUrl?: string | null) =>
    invoke<RepoAccess>("check_repo_access", { token, owner, repo, baseUrl: baseUrl ?? null }),
  storeToken: (accountId: string, token: string) =>
    invoke<void>("store_account_token", { ...tokenArgs(accountId), token }),
  getToken: (accountId: string) => invoke<string>("get_account_token", tokenArgs(accountId)),
  deleteToken: (accountId: string) =>
    invoke<void>("delete_account_token", tokenArgs(accountId)),
  createAccount: (
    provider: string,
    username: string,
    authType: string,
    baseUrl?: string
  ) => invoke<Account>("create_account", { provider, username, authType, baseUrl }),
  createHostRepository: (
    provider: string,
    token: string,
    repoName: string,
    baseUrl: string | null | undefined,
    privateRepo: boolean,
    org?: string | null,
    namespaceId?: number | null,
  ) =>
    invoke<string>("create_host_repository", {
      provider,
      token,
      repoName,
      baseUrl: baseUrl ?? null,
      privateRepo,
      org: org ?? null,
      namespaceId: namespaceId ?? null,
    }),
  listHostOrganizations: (provider: string, token: string, baseUrl?: string | null) =>
    invoke<HostOrganization[]>("list_host_organizations", {
      provider,
      token,
      baseUrl: baseUrl ?? null,
    }),
};
