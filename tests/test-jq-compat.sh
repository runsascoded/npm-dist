#!/usr/bin/env bash
# jq < 1.7 rejects variables named after keywords (e.g. `--arg include …` / `$include`), and the
# GitLab template's image installs jq 1.6. Newer jqs accept them, so running the scripts locally
# doesn't catch this; check the names statically instead.
#
# Run from anywhere:  bash gh/tests/test-jq-compat.sh
set -e

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$TEST_DIR/.." && pwd)"

KEYWORDS='and|as|catch|def|elif|else|end|foreach|if|import|include|label|module|or|reduce|then|try|__loc__'

PASS=0
FAIL=0

check() {
  local desc="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc"
    diff <(echo "$expected") <(echo "$actual") | sed 's/^/  /' || true
    FAIL=$((FAIL + 1))
  fi
}

# keyword_vars: print stdin's uses of keyword-named jq variables, one per line
keyword_vars() {
  grep -oE -e "--(arg|argjson|slurpfile|rawfile) +($KEYWORDS) " -e "[$]($KEYWORDS)([^A-Za-z0-9_]|$)" | sed -E 's/[^A-Za-z0-9_]+$//' || true
}

check "detects keyword-named variables, but not names that merely contain a keyword" '--arg include
$include
--argjson end
$end' "$(keyword_vars <<'EOF'
jq -n --arg include "$1" --arg included "$2" '($include | f) - ($included | f)'
jq -n --argjson end 1 --argjson as_of 2 '$as_of - $end'
EOF
)"

for script in "$REPO_ROOT"/scripts/*.sh; do
  check "$(basename "$script"): no keyword-named jq variables" "" "$(keyword_vars < "$script")"
done

echo ""
echo "================================"
echo "Passed: $PASS / $((PASS + FAIL))"
if [ "$FAIL" -gt 0 ]; then
  echo "Failed: $FAIL"
  exit 1
fi
