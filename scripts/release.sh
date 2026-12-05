#!/usr/bin/env bash
# Выпуск: тесты, архив, тег и выпуск в GitLab и на GitHub.
#   scripts/release.sh v1.0.0
# Токен GitLab с правом api — GITLAB_TOKEN или ~/.gitlab-api-token.
# Токен GitHub с правом Contents на запись — GITHUB_TOKEN или ~/.github-token.
# Тег на GitHub приносит зеркало GitLab (Settings → Repository → Mirroring repositories).
set -euo pipefail
V=${1:?версия, например v1.0.0}
[[ $V =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "версия вида v1.2.3" >&2; exit 1; }
GITLAB=${GITLAB_URL:-https://gitlab.jeekkaaaa.com}
PROJECT=${GITLAB_PROJECT:-root%2Frd450x-fan}
GITHUB_REPO=${GITHUB_REPO:-Jeekkaaaa/rd450x-fan}
FILES=(rd450x-fan.tar.gz rd450x-fan.tar.gz.sha256 install.sh)
cd "$(dirname "$0")/.."

[ -z "$(git status --porcelain)" ] || { echo "есть незакоммиченные изменения" >&2; exit 1; }
[ "$(git branch --show-current)" = main ] || { echo "выпуск — только с main" >&2; exit 1; }
grep -q "^## $V " CHANGELOG.md || { echo "в CHANGELOG.md нет раздела «## $V — дата»" >&2; exit 1; }
tests/run.sh >/dev/null || { echo "тесты не прошли: tests/run.sh" >&2; exit 1; }
scripts/build.sh "$V"

TOKEN=${GITLAB_TOKEN:-$(cat ~/.gitlab-api-token)}
API="$GITLAB/api/v4/projects/$PROJECT"
git tag -a "$V" -m "Выпуск $V"
git push -q origin main "$V"
for f in "${FILES[@]}"; do
	curl -fsS -H "PRIVATE-TOKEN: $TOKEN" --upload-file "dist/$f" "$API/packages/generic/rd450x-fan/$V/$f" >/dev/null
done
notes=$(awk -v v="$V" '$0 ~ "^## " v {f=1; next} /^## / && f {exit} f' CHANGELOG.md)
curl -fsS -H "PRIVATE-TOKEN: $TOKEN" -H "Content-Type: application/json" -X POST "$API/releases" -d "$(
	V="$V" NOTES="${notes:-Выпуск $V}" BASE="$API/packages/generic/rd450x-fan/$V" python3 -c '
import json, os
b = os.environ["BASE"]
links = [{"name": f, "url": b + "/" + f, "direct_asset_path": "/" + f, "link_type": "package" if f.endswith(".gz") else "other"}
         for f in ("rd450x-fan.tar.gz", "rd450x-fan.tar.gz.sha256", "install.sh")]
print(json.dumps({"tag_name": os.environ["V"], "name": os.environ["V"], "description": os.environ["NOTES"], "assets": {"links": links}}))')" >/dev/null
echo "выпуск $V в GitLab: $GITLAB/root/rd450x-fan/-/releases/$V"

GH_TOKEN=${GITHUB_TOKEN:-$(cat ~/.github-token 2>/dev/null || true)}
[ -n "$GH_TOKEN" ] || { echo "токена GitHub нет: выпуск только в GitLab"; exit 0; }
gh() { curl -fsS -H "Authorization: Bearer $GH_TOKEN" -H "Accept: application/vnd.github+json" "$@"; }
for id in $(curl -fsS -H "PRIVATE-TOKEN: $TOKEN" "$API/remote_mirrors" | python3 -c 'import sys,json;print(" ".join(str(m["id"]) for m in json.load(sys.stdin) if "github.com" in m["url"]))'); do
	curl -fsS -H "PRIVATE-TOKEN: $TOKEN" -X POST "$API/remote_mirrors/$id/sync" >/dev/null || true
done
for _ in $(seq 1 60); do
	gh -o /dev/null "https://api.github.com/repos/$GITHUB_REPO/git/ref/tags/$V" 2>/dev/null && break
	sleep 5
done
gh -o /dev/null "https://api.github.com/repos/$GITHUB_REPO/git/ref/tags/$V" || { echo "тег $V не дошёл до GitHub за 5 минут: проверьте зеркало" >&2; exit 1; }
rid=$(gh -X POST "https://api.github.com/repos/$GITHUB_REPO/releases" -d "$(
	V="$V" NOTES="${notes:-Выпуск $V}" python3 -c 'import json,os;print(json.dumps({"tag_name":os.environ["V"],"name":os.environ["V"],"body":os.environ["NOTES"]}))')" |
	python3 -c 'import sys,json;print(json.load(sys.stdin)["id"])')
for f in "${FILES[@]}"; do
	gh -H "Content-Type: application/octet-stream" --data-binary "@dist/$f" \
		"https://uploads.github.com/repos/$GITHUB_REPO/releases/$rid/assets?name=$f" >/dev/null
done
echo "выпуск $V на GitHub: https://github.com/$GITHUB_REPO/releases/tag/$V"
