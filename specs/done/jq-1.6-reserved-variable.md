# GitLab dist builds fail: `$include` is a reserved word in jq 1.6

From the pltly session, 2026-12-20. Blocks pltly's dist build, and any other GitLab consumer's, since the template's image has jq 1.6.

## Problem

`pkg_fields`, new in "Track `peerDependenciesMeta` and other install/bundling fields from source" (GitLab `d60e473`, GitHub `e0c26a1`), binds `--arg include` and reads `$include`. Before jq 1.7, a keyword can't be a variable's name:

```
jq: error: syntax error, unexpected include, expecting IDENT or __loc__ (Unix shell quoting issues?) at <top-level>, line 3:
    ($include | fields) - ($exclude | fields) | join(",")
jq: 1 compile error
```

The template installs jq with `apt-get`, which is 1.6 on Debian 12 (the template's own `node:20` image; the job installed `1.6-2.1+deb12u3`). It works locally (jq 1.8.2). The job failed before pushing anything: [pltly `build_dist`][job].

The template downloads the scripts from `raw/v1`, so consumers can't avoid this by pinning the template's `ref`.

## Fix

In `scripts/merge-dist-package.sh`, on both `v1` branches (the files are identical), rename the variable (`$exclude` isn't a keyword, but a pair reads better):

```bash
pkg_fields() {
  jq -nr --arg included "${1:-$DEFAULT_PKG_FIELDS}" --arg excluded "$2" '
    def fields: split(",") | map(gsub("^\\s+|\\s+$"; "")) | map(select(. != ""));
    ($included | fields) - ($excluded | fields) | join(",")
  '
}
```

I read the rest of that commit's jq and saw nothing else that 1.6 lacks, but haven't run it under 1.6.

## Test

The existing tests pass with a newer jq, so they can't catch this. Run `tests/` under jq 1.6 too, e.g. in the template's `node:20` container with `apt-get install -y jq`.

## Then

Retry pltly's [`build_dist`][job] (no new commit needed). Its `package.json` now has `peerDependenciesMeta` (`react-dom` is optional), so it needs that commit's new fields as well: reverting the commit isn't a good fix.

[job]: https://gitlab.com/runsascoded/js/pltly/-/jobs/19160665317

## Implemented

- `pkg_fields` uses `$included` / `$excluded`, in both repos.
- `tests/test-jq-compat.sh` fails if any script names a jq variable after a keyword, whichever jq is installed.
- Not run under jq 1.6 itself; retrying pltly's `build_dist` is the live check. The other builtins `pkg_fields` uses (`split`, `map`, `gsub`, `select`, array `-`, `join`) are long-standing, and the same `gsub` pattern was already used by `merge_dist_package_json` on GitLab.
