import { describe, expect, it } from "vitest";
import { collectHippoclawReleaseTagErrors } from "../scripts/hippoclaw-npm-release-check.ts";

describe("collectHippoclawReleaseTagErrors", () => {
  it("accepts hippoclaw tags within the two-day CalVer window", () => {
    expect(
      collectHippoclawReleaseTagErrors({
        releaseTag: "v2026.3.10",
        now: new Date("2026-03-11T12:00:00Z"),
      }),
    ).toEqual([]);
  });

  it("rejects tags outside the two-day CalVer window", () => {
    expect(
      collectHippoclawReleaseTagErrors({
        releaseTag: "v2026.3.10",
        now: new Date("2026-03-13T00:00:00Z"),
      }),
    ).toContainEqual(expect.stringContaining("must be within 2 days"));
  });

  it("rejects malformed hippoclaw tags", () => {
    expect(
      collectHippoclawReleaseTagErrors({
        releaseTag: "v2026.3.10-1",
        now: new Date("2026-03-10T00:00:00Z"),
      }),
    ).toContainEqual(expect.stringContaining("must match vYYYY.M.D or vYYYY.M.D-beta.N"));
  });
});
