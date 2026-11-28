# Change fragments

A PR that changes what players get (`core/`, `games/`, `assets/`, `tools/build.rb`) adds one file here, named after
its branch or topic, for example `changes/tectonic-summary-mark.md`:

```
---
bump: minor
---
- One line per change, written for players.
```

`patch` is a fix or tweak, `minor` a new feature or game, `major` a change that breaks existing installs or link
files. Never edit `version.json` or add a `CHANGELOG.md` heading: the `release` workflow turns the waiting fragments
into one version, changelog entry, tag and GitHub Release (`scripts/release.py`, `release.json`). Docs- and CI-only
PRs need no fragment. `python3 scripts/release.py plan` shows what the next release would be.
