# Development

[Русский](CONTRIBUTING.ru.md) · **English**

## Rules

- Logic lives in `lib/`, one file per topic; `lib/control.sh` holds only pure functions that do not touch the hardware.
- Every logic change comes with a check in `tests/run.sh`. Before committing: `tests/run.sh` and, if available, `shellcheck bin/rd450x-fan lib/*.sh install.sh scripts/*.sh`.
- Messages for people go only through `msg <key>` from `lib/i18n.sh`, with the string in both dictionaries (`MSG_EN` and `MSG_RU`); the tests catch a missing one. In `install.sh` use `m '<English>' '<Russian>'`: when installing via curl, the libraries are not there yet.
- Safety over silence: when in doubt, 100%.
- Commits are written in Russian, with a prefix: `feat(...)`, `fix(...)`, `refactor(...)`, `docs(...)`, `test(...)`, `chore(...)`.
- A notable change gets a line in the "Unreleased" section of both `CHANGELOG.md` and `CHANGELOG.ru.md`.
- When the architecture changes, update both documents: `docs/architecture.md` and `docs/architecture.ru.md`. The same goes for `CONTRIBUTING.md` and `CONTRIBUTING.ru.md`.

## Release

1. In `CHANGELOG.md` and `CHANGELOG.ru.md`, rename the "Unreleased" section to `## vX.Y.Z — date`.
2. `scripts/release.sh vX.Y.Z` runs the tests, builds the archive, tags and publishes the release on GitLab and GitHub (files `rd450x-fan.tar.gz`, `.sha256`, `install.sh`). The release notes are taken from `CHANGELOG.md`.

Tokens: GitLab — `GITLAB_TOKEN` or `~/.gitlab-api-token`, GitHub — `GITHUB_TOKEN` or `~/.github-token`. GitHub receives the code as a mirror of GitLab.
