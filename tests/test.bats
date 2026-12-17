#!/usr/bin/env bats

# Bats is a testing framework for Bash
# Documentation https://bats-core.readthedocs.io/en/stable/
# Bats libraries documentation https://github.com/ztombol/bats-docs

# For local tests, install bats-core, bats-assert, bats-file, bats-support
# And run this in the add-on root directory:
#   bats ./tests/test.bats
# To exclude release tests:
#   bats ./tests/test.bats --filter-tags '!release'
# For debugging:
#   bats ./tests/test.bats --show-output-of-passing-tests --verbose-run --print-output-on-failure

setup() {
  set -eu -o pipefail

  export GITHUB_REPO=trebormc/ddev-ai-workspace

  TEST_BREW_PREFIX="$(brew --prefix 2>/dev/null || true)"
  export BATS_LIB_PATH="${BATS_LIB_PATH}:${TEST_BREW_PREFIX}/lib:/usr/lib/bats"
  bats_load_library bats-assert
  bats_load_library bats-file
  bats_load_library bats-support

  export DIR="$(cd "$(dirname "${BATS_TEST_FILENAME}")/.." >/dev/null 2>&1 && pwd)"
  export PROJNAME="test-$(basename "${GITHUB_REPO}")"
  mkdir -p "${HOME}/tmp"
  export TESTDIR="$(mktemp -d "${HOME}/tmp/${PROJNAME}.XXXXXX")"
  export DDEV_NONINTERACTIVE=true
  export DDEV_NO_INSTRUMENTATION=true
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1 || true
  cd "${TESTDIR}"
  run ddev config --project-name="${PROJNAME}" --project-tld=ddev.site
  assert_success
  run ddev start -y
  assert_success
}

health_checks() {
  # Verify all child add-ons are installed
  run ddev add-on list --installed
  assert_success
  assert_output --partial "ddev-playwright-mcp"
  assert_output --partial "ddev-beads"
  assert_output --partial "ddev-agents-sync"
  assert_output --partial "ddev-opencode"
  assert_output --partial "ddev-claude-code"
  assert_output --partial "ddev-codex"
  assert_output --partial "ddev-ralph"
}

teardown() {
  set -eu -o pipefail
  ddev delete -Oy "${PROJNAME}" >/dev/null 2>&1
  if [ -n "${GITHUB_ENV:-}" ]; then
    [ -e "${GITHUB_ENV:-}" ] && echo "TESTDIR=${HOME}/tmp/${PROJNAME}" >> "${GITHUB_ENV}"
  else
    # agents-sync creates files owned by container UID, so sudo may be needed
    [ "${TESTDIR}" != "" ] && (rm -rf "${TESTDIR}" 2>/dev/null || sudo rm -rf "${TESTDIR}")
  fi
}

@test "install from directory" {
  set -eu -o pipefail
  echo "# ddev add-on get ${DIR} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${DIR}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}

# bats test_tags=release
@test "install from release" {
  set -eu -o pipefail
  echo "# ddev add-on get ${GITHUB_REPO} with project ${PROJNAME} in $(pwd)" >&3
  run ddev add-on get "${GITHUB_REPO}"
  assert_success
  run ddev restart -y
  assert_success
  health_checks
}

@test "AI_WORKSPACE_TOOLS installs only the listed tools and is saved" {
  set -eu -o pipefail
  run env AI_WORKSPACE_TOOLS=opencode ddev add-on get "${DIR}"
  assert_success
  assert_file_contains .ddev/.env.ddev-ai-workspace 'AI_WORKSPACE_TOOLS="opencode"'
  run ddev add-on list --installed
  assert_success
  assert_output --partial "ddev-opencode"
  assert_output --partial "ddev-ralph"
  refute_output --partial "ddev-claude-code"
  refute_output --partial "ddev-codex"

  # The saved file wins over the shell on the next update.
  run env AI_WORKSPACE_TOOLS=codex ddev add-on get "${DIR}"
  assert_success
  run ddev add-on list --installed
  refute_output --partial "ddev-codex"
}

@test "AI_WORKSPACE_TOOLS set with ddev dotenv: codex only, no Ralph" {
  set -eu -o pipefail
  run ddev dotenv set .ddev/.env.ddev-ai-workspace --ai-workspace-tools=codex
  assert_success
  run ddev add-on get "${DIR}"
  assert_success
  run ddev add-on list --installed
  assert_success
  assert_output --partial "ddev-codex"
  refute_output --partial "ddev-claude-code"
  refute_output --partial "ddev-opencode"
  refute_output --partial "ddev-ralph"
}

@test "AI_WORKSPACE_TOOLS with an unknown tool fails" {
  set -eu -o pipefail
  run env AI_WORKSPACE_TOOLS=opencode,cursor ddev add-on get "${DIR}"
  assert_failure
  assert_output --partial "unknown tool 'cursor'"
}
