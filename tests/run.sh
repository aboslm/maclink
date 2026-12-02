#!/usr/bin/env bash
#
# tests/run.sh — dependency-free test suite.
#
# These are deliberately unprivileged: they exercise argument handling,
# status reporting, failure paths and static hygiene. Anything that needs
# root is out of scope by design — the installer must be tested in a VM.

set -uo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd "$ROOT" || exit 1

PASS=0
FAIL=0

pass() { printf '  \033[32mok\033[0m   %s\n' "$1"; PASS=$((PASS + 1)); }
fail() { printf '  \033[31mFAIL\033[0m %s\n' "$1"; FAIL=$((FAIL + 1)); }

# check NAME PATTERN -- COMMAND...
check() {
  local name=$1 pattern=$2 out rc
  shift 3
  out=$("$@" 2>&1)
  rc=$?
  if [[ $rc -eq 0 ]] && grep -qE "$pattern" <<<"$out"; then
    pass "$name"
  else
    fail "$name (rc=$rc)"
    printf '%s\n' "$out" | head -4 | sed 's/^/         /'
  fi
}

# expect_fail NAME PATTERN -- COMMAND...   (non-zero exit AND matching output)
expect_fail() {
  local name=$1 pattern=$2 out rc
  shift 3
  out=$("$@" 2>&1)
  rc=$?
  if [[ $rc -ne 0 ]] && grep -qE "$pattern" <<<"$out"; then
    pass "$name"
  else
    fail "$name (rc=$rc)"
    printf '%s\n' "$out" | head -4 | sed 's/^/         /'
  fi
}

printf '\n\033[1mCLI contract\033[0m\n'
check "help exits 0 and shows usage" 'toggle' -- ./remote-access help
check "status runs unprivileged" 'tunnel|rustdesk' -- ./remote-access status
check "version is reported" '^remote-access [0-9]+\.[0-9]+\.[0-9]+' -- ./remote-access version
check "web panel reports its state" 'web panel: (on|off)' -- ./remote-access web
check "monitor self-test passes" 'self-test: rules ok' -- ./remote-access-monitor --self-test
check "monitor log verifies" 'ok:' -- ./remote-access-monitor --verify-log
expect_fail "unknown command exits non-zero" 'unknown command' -- ./remote-access nonsense
expect_fail "install.sh rejects unknown flags" 'unknown option' -- ./install.sh --nope
check "install.sh --help works" 'sudo \./install\.sh' -- ./install.sh --help
expect_fail "uninstall refuses to run unprivileged" 'run as root' -- ./uninstall.sh

printf '\n\033[1mDDNS failure paths\033[0m\n'
expect_fail "missing config is reported" 'no readable' -- \
  env DDNS_CONF=/nonexistent/ddns.conf ./ddns-update
tmpconf=$(mktemp)
printf 'PROVIDER=bogus\n' >"$tmpconf"
expect_fail "unknown provider is reported" "unknown PROVIDER" -- \
  env DDNS_CONF="$tmpconf" DDNS_STATE=/tmp/none.last ./ddns-update
rm -f "$tmpconf"

printf '\n\033[1mVerifier\033[0m\n'
out=$(./verify.sh 2>&1); rc=$?
if grep -q 'passed' <<<"$out" && [[ $rc -le 1 ]]; then
  pass "verify.sh completes and prints a summary"
else
  fail "verify.sh did not complete (rc=$rc)"
fi

printf '\n\033[1mStatic hygiene\033[0m\n'
bad_shebang=0
for f in install.sh remote-access ddns-update remote-access-watch verify.sh uninstall.sh; do
  head -1 "$f" | grep -q '^#!/usr/bin/env bash' || { bad_shebang=1; echo "    no shebang: $f"; }
done
[[ $bad_shebang -eq 0 ]] && pass "all scripts have a bash shebang" || fail "shebang missing"

if git ls-files -z 2>/dev/null | grep -zv '^tests/' | xargs -0 grep -lE '/home/[a-z]+/|2001:16a2' 2>/dev/null | grep -q .; then
  fail "tracked files contain personal paths or addresses"
  git ls-files -z | grep -zv '^tests/' | xargs -0 grep -lE '/home/[a-z]+/|2001:16a2' 2>/dev/null | sed 's/^/         /'
else
  pass "no personal paths or addresses in tracked files"
fi

if grep -qE '^mac/$' .gitignore && grep -qE '^\*\.conf$' .gitignore; then
  pass "generated keys and configs are gitignored"
else
  fail ".gitignore does not cover generated material"
fi

printf '\n\033[1m%s passed, %s failed\033[0m\n\n' "$PASS" "$FAIL"
[[ $FAIL -eq 0 ]]
