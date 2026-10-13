import { git } from "../ipc/git";
import { ensureRemoteBeforeSync } from "./ensureRemote";
import { HttpsTokenRequiredError, getBoundToken, remoteUrlIsHttp } from "./remoteSync";
import { SyncCancelledError } from "./syncRemote";
import type { TagAccountLookup } from "./pushTag";
import { splitRemoteBranch } from "./remoteBranchName";

export async function deleteBranchFromOrigin(
  activeRepoPath: string,
  remoteBranchName: string,
  getAccountForRepo: TagAccountLookup,
  toolbarAccountId?: string | null,
): Promise<void> {
  const parts = splitRemoteBranch(remoteBranchName);
  if (!parts) throw new Error(`"${remoteBranchName}" is not a remote branch`);
  if (!(await ensureRemoteBeforeSync(activeRepoPath))) {
    throw new SyncCancelledError();
  }
  const needsToken = await remoteUrlIsHttp(activeRepoPath, parts.remote);
  const creds = needsToken
    ? await getBoundToken(activeRepoPath, getAccountForRepo, toolbarAccountId)
    : null;
  if (needsToken && !creds) {
    throw new HttpsTokenRequiredError();
  }
  await git.deleteRemoteBranch(activeRepoPath, parts.remote, parts.branch, creds);
}
