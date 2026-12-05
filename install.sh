#!/usr/bin/env bash
# Установка rd450x-fan на хост с платой Lenovo RD450X (Proxmox VE, Debian, Ubuntu,
# Fedora/RHEL-семейство, Arch). Ставить на сам хост, не в контейнер: нужен /dev/ipmi0.
#
#   curl -fsSL https://github.com/Jeekkaaaa/rd450x-fan/releases/latest/download/install.sh | bash
#   bash install.sh               установить или обновить (настройки не трогает)
#   bash install.sh --uninstall   удалить, настройки оставить
#   bash install.sh --purge       удалить вместе с настройками
#
# Переменные (все необязательны):
#   RD450X_FAN_TARBALL   готовый архив выпуска; пусто — взять файлы рядом или скачать последний выпуск
#   RD450X_FAN_REPO      репозиторий на GitHub, откуда качать выпуск
#   RD450X_FAN_FORCE=1   ставить, даже если плата не RD450X
#   RD450X_FAN_ROOT      корень установки (для тестов), по умолчанию /
#   RD450X_FAN_NO_DEPS=1    не ставить пакеты
#   RD450X_FAN_NO_SYSTEMD=1 не трогать systemd и не проверять BMC
set -euo pipefail

REPO=${RD450X_FAN_REPO:-https://github.com/Jeekkaaaa/rd450x-fan}
TARBALL=${RD450X_FAN_TARBALL:-}
ROOT=${RD450X_FAN_ROOT:-}
ROOT=${ROOT%/}
DMI=${RD450X_FAN_DMI:-/sys/class/dmi/id/board_name}
ASSET=rd450x-fan.tar.gz
MODE=${1:-install}

say() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mВнимание:\033[0m %s\n' "$*" >&2; }
die() { printf '\033[1;31mОшибка:\033[0m %s\n' "$*" >&2; exit 1; }

BIN=$ROOT/usr/local/sbin/rd450x-fan
LIB=$ROOT/usr/local/lib/rd450x-fan
CONF=$ROOT/etc/default/rd450x-fan
UNIT=$ROOT/etc/systemd/system/rd450x-fan.service
use_systemd() { [ "${RD450X_FAN_NO_SYSTEMD:-0}" != 1 ]; }

[ -n "$ROOT" ] || [ "$(id -u)" = 0 ] || die "запустите от root"

uninstall() {
	if use_systemd && systemctl list-unit-files rd450x-fan.service >/dev/null 2>&1; then
		say "Останавливаю службу (вентиляторы вернутся на 100%)"
		systemctl disable --now rd450x-fan.service >/dev/null 2>&1 || true
	fi
	rm -f "$BIN" "$UNIT"
	rm -rf "$LIB"
	use_systemd && systemctl daemon-reload
	if [ "$1" = purge ]; then
		rm -f "$CONF" "$CONF.new"
		say "Удалено вместе с настройками"
	else
		say "Удалено; настройки остались в $CONF"
	fi
}

case $MODE in
install) ;;
--uninstall) uninstall keep; exit 0 ;;
--purge) uninstall purge; exit 0 ;;
*) die "неизвестный параметр $MODE (есть --uninstall и --purge)" ;;
esac

# Плата. Команда скорости — OEM-команда Lenovo; на других платах она может значить что угодно.
board=$(cat "$DMI" 2>/dev/null || true)
if [[ $board != *RD450X* ]]; then
	[ "${RD450X_FAN_FORCE:-0}" = 1 ] || die "плата «${board:-неизвестно}», а не RD450X. Если уверены — RD450X_FAN_FORCE=1"
	warn "плата «${board:-неизвестно}», ставлю по RD450X_FAN_FORCE=1"
fi

# Пакеты: ipmitool и smartmontools.
if [ "${RD450X_FAN_NO_DEPS:-0}" != 1 ]; then
	need=()
	command -v ipmitool >/dev/null || need+=(ipmitool)
	command -v smartctl >/dev/null || need+=(smartmontools)
	if [ ${#need[@]} -gt 0 ]; then
		say "Ставлю пакеты: ${need[*]}"
		if command -v apt-get >/dev/null; then
			export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
			apt-get update -qq && apt-get install -y -qq "${need[@]}" >/dev/null
		elif command -v dnf >/dev/null; then
			dnf install -y -q "${need[@]}" >/dev/null
		elif command -v pacman >/dev/null; then
			pacman -Sy --noconfirm --needed "${need[@]}" >/dev/null
		else
			die "не знаю, как поставить ${need[*]} в этой системе: поставьте сами и запустите снова"
		fi
	fi
fi

# Откуда брать файлы: архив, папка рядом со скриптом (распакованный выпуск или клон) или скачать.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
here=$(cd "$(dirname "${BASH_SOURCE[0]:-$0}")" 2>/dev/null && pwd || true)
if [ -n "$TARBALL" ]; then
	tar -xzf "$TARBALL" -C "$work"
	src=$work/rd450x-fan
elif [ -n "$here" ] && [ -f "$here/bin/rd450x-fan" ] && [ -f "$here/lib/control.sh" ]; then
	src=$here
else
	say "Скачиваю последний выпуск"
	curl -fsSL "$REPO/releases/latest/download/$ASSET" -o "$work/$ASSET"
	if curl -fsSL "$REPO/releases/latest/download/$ASSET.sha256" -o "$work/$ASSET.sha256" 2>/dev/null; then
		(cd "$work" && sha256sum -c --quiet "$ASSET.sha256") || die "контрольная сумма архива не сошлась"
	fi
	tar -xzf "$work/$ASSET" -C "$work"
	src=$work/rd450x-fan
fi
for f in bin/rd450x-fan lib/control.sh lib/sensors.sh lib/bmc.sh etc/rd450x-fan.default systemd/rd450x-fan.service; do
	[ -f "$src/$f" ] || die "в выпуске нет $f"
done

say "Копирую файлы"
install -d "$LIB" "$(dirname "$BIN")" "$(dirname "$CONF")" "$(dirname "$UNIT")"
install -m 0644 "$src"/lib/*.sh "$LIB/"
install -m 0755 "$src/bin/rd450x-fan" "$BIN"
install -m 0644 "$src/systemd/rd450x-fan.service" "$UNIT"
if [ -f "$CONF" ]; then
	install -m 0644 "$src/etc/rd450x-fan.default" "$CONF.new"
	echo "настройки $CONF оставлены как есть; новые значения по умолчанию — в $CONF.new"
else
	install -m 0644 "$src/etc/rd450x-fan.default" "$CONF"
fi

if use_systemd; then
	say "Проверяю связь с BMC"
	if ! RD450X_FAN_LIB=$LIB "$BIN" status; then
		die "BMC не отвечает по локальному IPMI (/dev/ipmi0). Служба не включена: вентиляторы остались под управлением BMC"
	fi
	say "Включаю службу"
	systemctl daemon-reload
	systemctl enable rd450x-fan.service >/dev/null 2>&1
	systemctl restart rd450x-fan.service
	sleep 3
	systemctl is-active --quiet rd450x-fan.service || die "служба не запустилась: journalctl -u rd450x-fan"
fi

say "Готово: $(RD450X_FAN_LIB=$LIB "$BIN" version 2>/dev/null || echo rd450x-fan)"
echo "  состояние:  rd450x-fan status"
echo "  журнал:     journalctl -u rd450x-fan -f"
echo "  настройки:  $CONF (после правки systemctl restart rd450x-fan)"
echo "  удалить:    bash install.sh --uninstall"
