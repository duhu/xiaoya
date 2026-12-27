# XiaoyaLauncher

## Verify
```sh
node Ops/lint-repo.mjs
swift test
npm --prefix Web run check && npm --prefix Web run build && node Ops/validate-app.mjs --all --built
```

## External Safety Gates
- Release via `./Ops/release-flow.sh` (`build` → `promote staging` → explicit user confirmation → `promote prod`). Never run `promote prod` unconfirmed.
- Never modify `bam.home` MLX LaunchAgents, `build/release-baselines/`, or `dev-xiaoai`.
