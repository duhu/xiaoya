# XiaoyaLauncher

## Verify
```sh
node Ops/lint-repo.mjs
swift test
npm --prefix Web run check && npm --prefix Web run build && node Ops/validate-app.mjs --all --built
```
Run `xcodegen generate` after editing `project.yml` or adding/removing Swift files.

## Irreversible Safety Gates
- Release via `./Ops/release-flow.sh` (`build` → `promote staging` → explicit user confirmation → `promote prod`). Never skip `staging` or run `promote prod` unconfirmed.
- Never overwrite `~/.xiaoya/release-signing.pem` with `keygen`.
- Never modify `bam.home` MLX LaunchAgents, `build/release-baselines/`, or `dev-xiaoai`.

## Native UI Restraint
- For macOS SwiftUI layout/restraint judgment calls not statically checkable (single-accent harmony, zero nested card-in-card boxes, one solid primary CTA per screen), see `docs/小芽视觉设计规范.md`.
