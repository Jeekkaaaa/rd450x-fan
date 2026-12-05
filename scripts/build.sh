#!/usr/bin/env bash
# Сборка архива выпуска: dist/rd450x-fan.tar.gz (+ .sha256) и dist/install.sh.
#   scripts/build.sh [версия]   по умолчанию — dev
set -euo pipefail
V=${1:-dev}
cd "$(dirname "$0")/.."
out=dist/rd450x-fan
rm -rf dist && mkdir -p "$out"
cp -r bin lib etc systemd tests install.sh LICENSE README.md README.ru.md "$out/"
sed -i "s/^VERSION=dev$/VERSION=$V/" "$out/bin/rd450x-fan"
tar -czf dist/rd450x-fan.tar.gz -C dist rd450x-fan
cp install.sh dist/install.sh
(cd dist && sha256sum rd450x-fan.tar.gz >rd450x-fan.tar.gz.sha256)
echo "собран dist/rd450x-fan.tar.gz ($V)"
