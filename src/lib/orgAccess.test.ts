import { describe, expect, it } from "vitest";
import { isForeignOwner, parseGithubRemote } from "./orgAccess";

describe("parseGithubRemote", () => {
  it("parses https and ssh remotes", () => {
    const expected = { owner: "360f-tech", repo: "360f-identity-provider" };
    expect(parseGithubRemote("https://github.com/360f-tech/360f-identity-provider.git")).toEqual(expected);
    expect(parseGithubRemote("git@github.com:360f-tech/360f-identity-provider.git")).toEqual(expected);
    expect(parseGithubRemote("https://github.com/360f-tech/360f-identity-provider")).toEqual(expected);
  });

  it("returns null for non-GitHub remotes", () => {
    expect(parseGithubRemote("https://gitlab.com/a/b.git")).toBeNull();
  });
});

describe("isForeignOwner", () => {
  it("compares case-insensitively", () => {
    expect(isForeignOwner("360f-tech", "cuongquach360f")).toBe(true);
    expect(isForeignOwner("CuongQuach360f", "cuongquach360f")).toBe(false);
  });
});
