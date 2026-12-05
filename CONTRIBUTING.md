# Разработка

## Правила

- Логика — в `lib/`, по файлу на тему; в `lib/control.sh` только чистые функции без обращения к железу.
- Каждое изменение логики — с проверкой в `tests/run.sh`. Перед коммитом: `tests/run.sh` и, если есть, `shellcheck bin/rd450x-fan lib/*.sh install.sh scripts/*.sh`.
- Безопасность важнее тишины: при любой неясности — 100%.
- Коммиты по-русски, с префиксом: `feat(...)`, `fix(...)`, `refactor(...)`, `docs(...)`, `test(...)`, `chore(...)`.
- Заметное изменение — строка в `CHANGELOG.md` в разделе «Не выпущено».

## Выпуск

1. В `CHANGELOG.md` раздел «Не выпущено» переименовать в `## vX.Y.Z — дата`.
2. `scripts/release.sh vX.Y.Z` — тесты, архив, тег, выпуск в GitLab и на GitHub (файлы `rd450x-fan.tar.gz`, `.sha256`, `install.sh`).

Токены: GitLab — `GITLAB_TOKEN` или `~/.gitlab-api-token`, GitHub — `GITHUB_TOKEN` или `~/.github-token`. На GitHub код приходит зеркалом из GitLab.
