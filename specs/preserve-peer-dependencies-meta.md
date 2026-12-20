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
