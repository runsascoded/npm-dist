# Carry `peerDependenciesMeta` into dist `package.json`

*(From the `$c/hccs/hbt` session, 2026-09-27.)*

## Bug

`scripts/build-dist.sh`'s `DEFAULT_PKG_FIELDS` includes `peerDependencies` but not `peerDependenciesMeta`, so a dist build takes the source's peer *list* but keeps whatever `peerDependenciesMeta` the previous dist `package.json` had (via `merge_dist_package_json`).

Observed on `@rdub/file-tree`: source `a0c7128` marks all 12 peers optional; its dist build `a685b4b` marks only `react`, `react-dom`, `react-router-dom` optional (stale). A consumer with pnpm's default `autoInstallPeers: true` then tries to install every non-optional peer — including `@rdub/treemap: "*"`, which isn't on npm:

```
ERR_PNPM_FETCH_404  GET https://registry.npmjs.org/@rdub%2Ftreemap: Not Found - 404
```

(hbt works around it with `pnpm.packageExtensions` re-marking them optional in `www/package.json`.)

## Fix

- Add `peerDependenciesMeta` to `DEFAULT_PKG_FIELDS`, next to `peerDependencies`. Check whether the merge treats listed fields as "replace from source" (needed: a peer that stops being optional, or is removed, must not linger from the old dist `package.json`).
- Audit the other fields a consumer's package manager reads that the default list omits: `peerDependenciesMeta`, `engines`, `os`/`cpu`, `sideEffects` (bundlers use it for tree-shaking), `types`/`typings` (if not via `exports`), `module`, `browser`, `imports`. Include the ones that matter for installs/bundling; document the list in the README.
- Test: a fixture source `package.json` with optional peers → dist `package.json` has identical `peerDependenciesMeta`; and a second build after the source drops an optional peer → it's gone from dist.

## After

Rebuild `@rdub/file-tree`'s dist (any push to its `main`), then hbt can drop its `packageExtensions` workaround.

## Implemented

- `DEFAULT_PKG_FIELDS` moved from `build-dist.sh` to `scripts/merge-dist-package.sh`, and gained `peerDependenciesMeta`, `engines`, `os`, `cpu`, `libc`, `sideEffects`, `types`, `typings`, `typesVersions`, `module`, `browser` and `imports`. Listed fields were already replaced wholesale from source (see `merged-fields-replace.md`), so a peer that stops being optional doesn't linger.
- New `pkg_fields <include> <exclude>` computes the effective list, matching whole field names. The old `pkg_exclude` handling deleted substrings, so excluding `peerDependencies` or `type` would have mangled `peerDependenciesMeta` / `types`.
- A listed field that's absent from source is removed from dist. Surveyed local clones of consumers: none loses a field from this (`geo-sankey`, whose source `types` / `module` point at `src/`, sets them with `pkg_kvs`, which is applied after the merge). `package_dir` / `pkgs` builds use `pnpm pack`, not this list, and are unaffected.
- `tests/test-build-dist.sh` runs the real `build-dist.sh` for two consecutive builds and compares the whole dist `package.json`.
- Same changes in the GitLab repo.

Not changed: in flatten mode only string *values* are rewritten (`./dist/x` → `./x`), so the keys of an object-valued `browser` field keep their `./dist/` prefix. No surveyed consumer has one.
