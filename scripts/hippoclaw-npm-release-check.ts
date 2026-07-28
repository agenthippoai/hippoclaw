#!/usr/bin/env -S node --import tsx

import { execFileSync } from "node:child_process";
import { pathToFileURL } from "node:url";
import { parseReleaseVersion, utcCalendarDayDistance } from "./openclaw-npm-release-check.ts";

const MAX_CALVER_DISTANCE_DAYS = 2;

export function collectHippoclawReleaseTagErrors(params: {
  releaseTag: string;
  releaseSha?: string;
  releaseMainRef?: string;
  now?: Date;
}): string[] {
  const errors: string[] = [];
  const releaseTag = params.releaseTag.trim();
  const now = params.now ?? new Date();

  if (!releaseTag.startsWith("v")) {
    errors.push(`Release tag must start with "v"; found "${releaseTag || "<missing>"}".`);
  }

  const tagVersion = releaseTag.startsWith("v") ? releaseTag.slice(1) : releaseTag;
  const parsedTag = parseReleaseVersion(tagVersion);
  if (parsedTag === null) {
    errors.push(
      `Release tag must match vYYYY.M.D or vYYYY.M.D-beta.N; found "${releaseTag || "<missing>"}".`,
    );
  }

  if (parsedTag !== null) {
    const dayDistance = utcCalendarDayDistance(parsedTag.date, now);
    if (dayDistance > MAX_CALVER_DISTANCE_DAYS) {
      const nowLabel = now.toISOString().slice(0, 10);
      const versionDate = parsedTag.date.toISOString().slice(0, 10);
      errors.push(
        `Release version ${tagVersion} is ${dayDistance} days away from current UTC date ${nowLabel}; release CalVer date ${versionDate} must be within ${MAX_CALVER_DISTANCE_DAYS} days.`,
      );
    }
  }

  if (params.releaseSha?.trim() && params.releaseMainRef?.trim()) {
    try {
      execFileSync(
        "git",
        ["merge-base", "--is-ancestor", params.releaseSha, params.releaseMainRef],
        { stdio: "ignore" },
      );
    } catch {
      errors.push(
        `Tagged commit ${params.releaseSha} is not contained in ${params.releaseMainRef}.`,
      );
    }
  }

  return errors;
}

function main(): number {
  const errors = collectHippoclawReleaseTagErrors({
    releaseTag: process.env.RELEASE_TAG ?? "",
    releaseSha: process.env.RELEASE_SHA,
    releaseMainRef: process.env.RELEASE_MAIN_REF,
  });

  if (errors.length > 0) {
    for (const error of errors) {
      console.error(`hippoclaw-npm-release-check: ${error}`);
    }
    return 1;
  }

  const tagVersion = (process.env.RELEASE_TAG ?? "").trim().replace(/^v/, "");
  const parsedVersion = parseReleaseVersion(tagVersion);
  const channel = parsedVersion?.channel ?? "unknown";
  const dayDistance =
    parsedVersion === null
      ? "unknown"
      : String(utcCalendarDayDistance(parsedVersion.date, new Date()));
  console.log(
    `hippoclaw-npm-release-check: validated ${channel} release ${tagVersion} (${dayDistance} day UTC delta).`,
  );
  return 0;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  process.exit(main());
}
