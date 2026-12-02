import { describe, expect, it } from "vitest";
import { splitRemoteBranch } from "./remoteBranchName";

describe("splitRemoteBranch", () => {
  it("splits remote and branch, keeping slashes in the branch", () => {
    expect(splitRemoteBranch("origin/main")).toEqual({ remote: "origin", branch: "main" });
    expect(splitRemoteBranch("origin/feature/login")).toEqual({
      remote: "origin",
      branch: "feature/login",
    });
  });

  it("rejects names that are not remote branches", () => {
    expect(splitRemoteBranch("main")).toBeNull();
    expect(splitRemoteBranch("origin/")).toBeNull();
    expect(splitRemoteBranch("/x")).toBeNull();
  });
});
