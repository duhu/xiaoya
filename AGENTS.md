# XiaoyaLauncher

## Verify
```sh
node Ops/lint-repo.mjs
swift test
swift test --package-path Tools/ExamCropPrototype
```

## External Safety Gates
- Release via `./Ops/release-flow.sh` (`build` → `promote staging` → explicit user confirmation → `promote prod`). Never run `promote prod` unconfirmed.
- Never modify `bam.home` MLX LaunchAgents, `build/release-baselines/`, or `dev-xiaoai`.

## Release Train（发版列车）
- Project release behavior (targets, version bump files, modes, release command) is declared in `.nxt-release.json` and driven by the global CLI `nxt-release-train` (`~/.local/bin/nxt-release-train`).
- After local tests pass and changes are committed to `main`, enqueue into the coalescing Release Train instead of running the release pipeline directly:
  `nxt-release-train enqueue --targets auto --notes "<concise summary>"`
  It returns immediately, merges concurrent sessions into a single wave, bumps the version, runs `./Ops/release-flow.sh build` + `promote staging`, and notifies the global 「发版专员」 Bot.
- Modes: `--stage` (default, staging on bam.server only) or `--stage-prod` (staging + promote prod on bam.home). Never choose `--stage-prod` without explicit user confirmation.
- Parallel sessions MUST NOT run `./Ops/release-flow.sh` (build/promote) or bump `project.yml` / `App/Resources/Info.plist` by hand — the Release Train owns the shared release lock and version bump.
- Inspect / control the queue: `nxt-release-train status --project dev-xiaoya --json`, `dispatch`, `retry`, `delay`, `clear`.
