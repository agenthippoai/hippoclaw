#!/usr/bin/env bash
# Publish @agenthippo-ai/hippoclaw to npm (Agent Anywhere gateway).
#
# Staging publish keeps the monorepo package name as "openclaw" for workspace dev;
# the published artifact is scoped @agenthippo-ai/hippoclaw.
#
# Usage (from hippoclaw repo root):
#   ./scripts/publish-hippoclaw-npm.sh              # publish
#   ./scripts/publish-hippoclaw-npm.sh --dry-run    # pack only
#   ./scripts/publish-hippoclaw-npm.sh --skip-build # dist/ already built
#
# Optional env:
#   RELEASE_VERSION   defaults to YYYY.M.D (UTC)
#   NPM_TAG           defaults to latest
#   NPM_TOKEN         npm auth token (set directly or via LOCAL_ENV_FILE)
#   LOCAL_ENV_FILE    optional local env file to source (never used in CI)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
STAGING="${REPO_ROOT}/dist/npm-hippoclaw-publish"
NPM_PACKAGE="@agenthippo-ai/hippoclaw"
FORBIDDEN_STAGING_PATHS=(
  "dist/OpenClaw.app"
)
DRY_RUN=0
SKIP_BUILD=0

if [[ -n "${LOCAL_ENV_FILE:-}" && -f "${LOCAL_ENV_FILE}" ]]; then
  # shellcheck disable=SC1090
  set -a
  source "${LOCAL_ENV_FILE}"
  set +a
fi

usage() {
  cat <<'EOF'
Usage: scripts/publish-hippoclaw-npm.sh [options]

Publishes @agenthippo-ai/hippoclaw to the npm registry (public).

Options:
  --dry-run     Build staging dir and npm pack only (no publish)
  --skip-build  Skip pnpm build + ui:build
  -h, --help    Show this help
EOF
}

log() { printf '[publish-hippoclaw-npm] %s\n' "$*"; }
fail() { printf '[publish-hippoclaw-npm] ERROR: %s\n' "$*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dry-run) DRY_RUN=1; shift ;;
    --skip-build) SKIP_BUILD=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) fail "Unknown option: $1" ;;
  esac
done

default_release_version() {
  node -e 'const d=new Date(); process.stdout.write(`${d.getUTCFullYear()}.${d.getUTCMonth()+1}.${d.getUTCDate()}`)'
}

RELEASE_VERSION="${RELEASE_VERSION:-$(default_release_version)}"
NPM_TAG="${NPM_TAG:-latest}"

if [[ "${SKIP_BUILD}" != "1" ]]; then
  log "Building hippoclaw (pnpm build + ui:build)…"
  (
    cd "${REPO_ROOT}"
    pnpm build
    pnpm ui:build
  )
fi

[[ -f "${REPO_ROOT}/dist/entry.mjs" || -f "${REPO_ROOT}/dist/entry.js" ]] \
  || fail "Missing dist/entry.* — run build first"
[[ -f "${REPO_ROOT}/dist/control-ui/index.html" ]] \
  || fail "Missing dist/control-ui/index.html — run ui:build first"

log "Staging ${NPM_PACKAGE}@${RELEASE_VERSION}"
rm -rf "${STAGING}"
mkdir -p "${STAGING}"

copy_path() {
  local src="$1"
  [[ -e "${REPO_ROOT}/${src}" ]] || return 0
  local dest="${STAGING}/${src}"
  mkdir -p "$(dirname "${dest}")"
  if [[ -d "${REPO_ROOT}/${src}" ]]; then
    cp -R "${REPO_ROOT}/${src}" "${dest}"
  else
    cp "${REPO_ROOT}/${src}" "${dest}"
  fi
}

for path in \
  CHANGELOG.md \
  LICENSE \
  openclaw.mjs \
  README-header.png \
  README.md \
  assets \
  dist \
  docs \
  extensions \
  skills; do
  copy_path "${path}"
done

for forbidden in "${FORBIDDEN_STAGING_PATHS[@]}"; do
  rm -rf "${STAGING}/${forbidden}"
  [[ ! -e "${STAGING}/${forbidden}" ]] \
    || fail "Forbidden path in staging pack: ${forbidden}"
done

node - "${REPO_ROOT}/package.json" "${STAGING}/package.json" "${RELEASE_VERSION}" <<'EOF'
const fs = require("fs");
const [rootPkgPath, outPath, version] = process.argv.slice(2);
const root = JSON.parse(fs.readFileSync(rootPkgPath, "utf8"));
const pkg = {
  ...root,
  name: "@agenthippo-ai/hippoclaw",
  version,
  author: "AgentHippo <dev@agenthippo.ai>",
  homepage: "https://github.com/agenthippoai/hippoclaw#readme",
  repository: {
    type: "git",
    url: "git+https://github.com/agenthippoai/hippoclaw.git",
  },
  bugs: {
    url: "https://github.com/agenthippoai/hippoclaw/issues",
  },
  publishConfig: {
    access: "public",
  },
};
delete pkg.scripts?.prepare;
delete pkg.scripts?.prepack;
fs.writeFileSync(outPath, JSON.stringify(pkg, null, 2) + "\n");
EOF

log "npm whoami: $(npm whoami 2>/dev/null || echo '(not logged in)')"
(
  cd "${STAGING}"
  if [[ -n "${NPM_TOKEN:-}" ]]; then
    printf '//registry.npmjs.org/:_authToken=%s\n' "${NPM_TOKEN}" > .npmrc
    export NPM_CONFIG_USERCONFIG="${STAGING}/.npmrc"
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      log "Using NPM_TOKEN from GitHub Actions"
    elif [[ -n "${LOCAL_ENV_FILE:-}" ]]; then
      log "Using NPM_TOKEN from ${LOCAL_ENV_FILE}"
    else
      log "Using NPM_TOKEN from environment"
    fi
  fi
  log "npm pack (preview)…"
  npm pack --dry-run 2>&1 | tail -5
  if [[ "${DRY_RUN}" == "1" ]]; then
    npm pack
    log "Dry run complete — tarball in ${STAGING}"
    exit 0
  fi
  EXISTING="$(npm view "${NPM_PACKAGE}@${RELEASE_VERSION}" version 2>/dev/null || true)"
  if [[ -n "${EXISTING}" ]]; then
    fail "Version ${RELEASE_VERSION} already published on npm. Set RELEASE_VERSION to bump."
  fi
  log "Publishing ${NPM_PACKAGE}@${RELEASE_VERSION} (tag: ${NPM_TAG})…"
  publish_args=(--access public --tag "${NPM_TAG}")
  if [[ "${RELEASE_VERSION}" == *-beta.* ]]; then
    publish_args=(--access public --tag beta)
  fi
  if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
    publish_args+=(--provenance)
  fi
  npm publish "${publish_args[@]}"
)

log "Done. Install: npm install -g ${NPM_PACKAGE}@${RELEASE_VERSION}"
