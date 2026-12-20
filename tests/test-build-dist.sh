#!/usr/bin/env bash
# End-to-end tests for build-dist.sh's package.json handling: run the real script against a
# scratch source repo + bare remote, and compare the dist branch's whole package.json.
#
# Run from anywhere:  bash gh/tests/test-build-dist.sh
set -e

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$TEST_DIR/.." && pwd)"

WORK=$(mktemp -d -t build-dist-test.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

# Ignore the user's git config (hooks, default remote name, etc.)
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com

PASS=0
FAIL=0

# Compare two JSON snippets as canonicalized strings.
check_json() {
  local desc="$1" expected="$2" actual="$3"
  local expected_norm actual_norm
  expected_norm=$(echo "$expected" | jq -S .)
  actual_norm=$(echo "$actual" | jq -S .)
  if [ "$expected_norm" = "$actual_norm" ]; then
    echo "PASS: $desc"
    PASS=$((PASS + 1))
  else
    echo "FAIL: $desc"
    diff <(echo "$expected_norm") <(echo "$actual_norm") | sed 's/^/  /' || true
    FAIL=$((FAIL + 1))
  fi
}

# new_repo <name>: bare remote + empty source repo, left as the current directory
new_repo() {
  git init -q --bare "$WORK/$1.git"
  git init -q -b main "$WORK/$1"
  cd "$WORK/$1"
  git remote add origin "$WORK/$1.git"
}

# build [VAR=value...]: commit package.json (stdin) as source, run build-dist.sh on it in a fresh
# clone (as CI does), push the dist branch, and print its package.json
BUILDS=0
build() {
  local sha clone log
  BUILDS=$((BUILDS + 1))
  cat > package.json
  git add package.json
  git commit -q -m "source $BUILDS"
  git push -q origin main
  sha=$(git rev-parse HEAD)
  clone="$WORK/clone-$(basename "$PWD")-$sha"
  log="$clone.log"
  git clone -q -o origin -b main "$PWD/../$(basename "$PWD").git" "$clone"
  (
    cd "$clone"
    mkdir dist
    touch dist/index.js dist/index.d.ts dist/internal.js dist/style.css
    env VERSION_SUFFIX=false CI_COMMIT_SHA="$sha" "$@" bash "$REPO_ROOT/scripts/build-dist.sh" "$sha"
    git push -q origin dist
  ) > "$log" 2>&1 || { cat "$log" >&2; return 1; }
  git -C "$clone" show dist:package.json
}

# ----- Fields read by package managers and bundlers track source -----
new_repo fields

actual=$(build <<'EOF'
{
  "name": "pkg",
  "version": "0.1.0",
  "main": "./dist/index.js",
  "module": "./dist/index.js",
  "types": "./dist/index.d.ts",
  "browser": "./dist/internal.js",
  "imports": { "#internal": "./dist/internal.js" },
  "sideEffects": ["./dist/style.css"],
  "engines": { "node": ">=18" },
  "os": ["darwin"],
  "scripts": { "build": "tsc" },
  "devDependencies": { "typescript": "^5" },
  "peerDependencies": { "react": ">=18", "yaml": "^2", "zod": "^3" },
  "peerDependenciesMeta": { "react": { "optional": true }, "yaml": { "optional": true }, "zod": { "optional": true } }
}
EOF
)
check_json "first build: dist package.json has source's fields, with paths flattened" '{
  "name": "pkg",
  "version": "0.1.0",
  "main": "./index.js",
  "module": "./index.js",
  "types": "./index.d.ts",
  "browser": "./internal.js",
  "imports": { "#internal": "./internal.js" },
  "sideEffects": ["./style.css"],
  "engines": { "node": ">=18" },
  "os": ["darwin"],
  "peerDependencies": { "react": ">=18", "yaml": "^2", "zod": "^3" },
  "peerDependenciesMeta": { "react": { "optional": true }, "yaml": { "optional": true }, "zod": { "optional": true } }
}' "$actual"

# `react` stops being optional, `zod` is dropped, `cmdk` is new and optional; `module`, `browser`
# and `os` are dropped, the rest change.
actual=$(build <<'EOF'
{
  "name": "pkg",
  "version": "0.2.0",
  "main": "./dist/index.js",
  "types": "./dist/main.d.ts",
  "imports": { "#other": "./dist/other.js" },
  "sideEffects": false,
  "engines": { "node": ">=22" },
  "cpu": ["arm64"],
  "peerDependencies": { "react": ">=18", "yaml": "^2", "cmdk": "^1" },
  "peerDependenciesMeta": { "yaml": { "optional": true }, "cmdk": { "optional": true } }
}
EOF
)
check_json "second build: changed, added and removed fields all follow source" '{
  "name": "pkg",
  "version": "0.1.0",
  "main": "./index.js",
  "types": "./main.d.ts",
  "imports": { "#other": "./other.js" },
  "sideEffects": false,
  "engines": { "node": ">=22" },
  "cpu": ["arm64"],
  "peerDependencies": { "react": ">=18", "yaml": "^2", "cmdk": "^1" },
  "peerDependenciesMeta": { "yaml": { "optional": true }, "cmdk": { "optional": true } }
}' "$actual"

# ----- Excluding a field leaves fields whose names contain it alone -----
new_repo exclude

build > /dev/null <<'EOF'
{
  "name": "pkg",
  "version": "0.1.0",
  "type": "module",
  "types": "./dist/index.d.ts",
  "peerDependencies": { "react": ">=17" },
  "peerDependenciesMeta": { "react": { "optional": true } }
}
EOF
actual=$(build PKG_EXCLUDE="type, peerDependencies" <<'EOF'
{
  "name": "pkg",
  "version": "0.1.0",
  "type": "commonjs",
  "types": "./dist/main.d.ts",
  "peerDependencies": { "react": ">=18" },
  "peerDependenciesMeta": { "react": { "optional": false } }
}
EOF
)
check_json "excluding type and peerDependencies: types and peerDependenciesMeta still track source" '{
  "name": "pkg",
  "version": "0.1.0",
  "type": "module",
  "types": "./main.d.ts",
  "peerDependencies": { "react": ">=17" },
  "peerDependenciesMeta": { "react": { "optional": false } }
}' "$actual"

echo ""
echo "================================"
echo "Passed: $PASS / $((PASS + FAIL))"
if [ "$FAIL" -gt 0 ]; then
  echo "Failed: $FAIL"
  exit 1
fi
