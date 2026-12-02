import { describe, expect, it } from "vitest";
import { groupTagsByPrefix, tagPrefix } from "./tagGroups";

describe("tagPrefix", () => {
  it("splits on slash, dash/underscore, then leading letters", () => {
    expect(tagPrefix("release/1.0")).toBe("release");
    expect(tagPrefix("build-42")).toBe("build");
    expect(tagPrefix("qa_7")).toBe("qa");
    expect(tagPrefix("v1.2.3")).toBe("v");
    expect(tagPrefix("latest")).toBe("");
  });
});

describe("groupTagsByPrefix", () => {
  it("groups shared prefixes and folds singletons into the ungrouped bucket", () => {
    const groups = groupTagsByPrefix(["rel/b", "rel/a", "build-1", "latest", "v1", "v2"]);
    expect(groups).toEqual([
      { prefix: "rel", tags: ["rel/a", "rel/b"] },
      { prefix: "v", tags: ["v1", "v2"] },
      { prefix: "", tags: ["build-1", "latest"] },
    ]);
  });

  it("returns no groups for no tags", () => {
    expect(groupTagsByPrefix([])).toEqual([]);
  });
});
