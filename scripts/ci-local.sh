#!/usr/bin/env bash
# Runs the same jobs as .github/workflows/ci.yml on this Mac, for when GitHub Actions is
# unavailable. Never touches ~/.narada, the export folder or the live bridge on :4040.
#   scripts/ci-local.sh            all jobs
#   scripts/ci-local.sh test       one job: test | clean-home | menubar
set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"
JOBS=("${@:-test clean-home menubar}")
JOBS=(${JOBS[@]})
FAILED=()
LOGDIR="$(mktemp -d -t narada-ci-local)"

step() {
  local job="$1" name="$2"
  shift 2
  local log="$LOGDIR/${job}-$(echo "$name" | tr -c 'a-zA-Z0-9' '-').log"
  local t0=$SECONDS
  if "$@" >"$log" 2>&1; then
    printf "  \033[32m✔\033[0m %-28s %3ss\n" "$name" $((SECONDS - t0))
  else
    printf "  \033[31m✘\033[0m %-28s %3ss  (log: %s)\n" "$name" $((SECONDS - t0)) "$log"
    tail -15 "$log" | sed 's/^/      /'
    FAILED+=("$job: $name")
  fi
}

job_test() {
  echo "▶ test"
  step test "typecheck" bunx tsc --noEmit
  step test "check-obsidian" bun run scripts/check-obsidian.ts
  step test "dead-exports" bun run scripts/dead-exports.ts
  step test "lint-invariants" bun run lint:invariants
  step test "check-screenshots" bun run check:screenshots
  step test "unit (bun test lib/)" bun test lib/
  # test_suite.ts isolates itself (scripts/e2e-isolation.ts) and refuses :4040.
  step test "e2e (test_suite.ts)" env CI=true bun run test_suite.ts
}

clean_home() {
  local home bridge proj rc=0
  home="$(mktemp -d)"
  mkdir -p "$home/.bun/bin" && ln -sf "$(command -v bun)" "$home/.bun/bin/bun"
  (
    export HOME="$home" PORT=4699
    unset OBSIDIAN_VAULT_PATH NARADA_EXPORT_DIR NARADA_HOME
    bun run http-server.ts >/dev/null 2>&1 &
    bridge=$!
    trap 'kill $bridge 2>/dev/null || true' EXIT
    for _ in $(seq 1 40); do curl -sf "http://127.0.0.1:$PORT/health" >/dev/null && break; sleep 0.1; done
    proj="$(mktemp -d)/clean-proj"
    mkdir -p "$proj" && git init -q "$proj"
    bun run cli.ts init "$proj" "Clean-home CI goal" &&
      bun run cli.ts connect --status &&
      bun run cli.ts doctor &&
      bun test lib/zerotouch.e2e.test.ts
  ) || rc=$?
  rm -rf "$home"
  return $rc
}

job_clean_home() {
  echo "▶ clean-home"
  step clean-home "init, connect, doctor, zerotouch" clean_home
}

# Command Line Tools: the macOS 27 SDK lacks the SwiftUIMacros plugin, and the Testing macros
# plugin lives in a subfolder SwiftPM does not search. Pick a working SDK and pass the plugin path.
swift_flags() {
  local plugins=/Library/Developer/CommandLineTools/usr/lib/swift/host/plugins/testing
  SWIFT_FLAGS=()
  [[ -d "$plugins" ]] && SWIFT_FLAGS+=(-Xswiftc -plugin-path -Xswiftc "$plugins")
  if [[ -z "${SDKROOT:-}" ]] && ! swift build --package-path menubar >/dev/null 2>&1; then
    for sdk in /Library/Developer/CommandLineTools/SDKs/MacOSX26*.sdk; do
      [[ -d "$sdk" ]] && export SDKROOT="$sdk" && break
    done
  fi
}

job_menubar() {
  echo "▶ menubar${SDKROOT:+ (SDKROOT=$SDKROOT)}"
  swift_flags
  step menubar "swift build" swift build --package-path menubar
  step menubar "swift test" swift test --package-path menubar "${SWIFT_FLAGS[@]}"
}

for job in "${JOBS[@]}"; do
  case "$job" in
    test) job_test ;;
    clean-home) job_clean_home ;;
    menubar) job_menubar ;;
    *) echo "unknown job: $job (test | clean-home | menubar)" >&2; exit 64 ;;
  esac
done

echo
if ((${#FAILED[@]})); then
  echo -e "\033[31mLocal CI failed:\033[0m ${FAILED[*]}"
  exit 1
fi
echo -e "\033[32mLocal CI green\033[0m (logs: $LOGDIR)"
