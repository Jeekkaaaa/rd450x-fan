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
#   RD450X_FAN_NO_TESTS=1   не прогонять тесты перед установкой
#   RD450X_FAN_CALIBRATE    1 — подобрать минимальную скорость и при обновлении,
#                           0 — не подбирать; по умолчанию — только при первой установке
#   RD450X_FAN_LANG      en или ru; по умолчанию — MSG_LANG из настроек, иначе по локали
set -euo pipefail

REPO=${RD450X_FAN_REPO:-https://github.com/Jeekkaaaa/rd450x-fan}
TARBALL=${RD450X_FAN_TARBALL:-}
ROOT=${RD450X_FAN_ROOT:-}
ROOT=${ROOT%/}
DMI=${RD450X_FAN_DMI:-/sys/class/dmi/id/board_name}
ASSET=rd450x-fan.tar.gz
MODE=${1:-install}

BIN=$ROOT/usr/local/sbin/rd450x-fan
LIB=$ROOT/usr/local/lib/rd450x-fan
CONF=$ROOT/etc/default/rd450x-fan
UNIT=$ROOT/etc/systemd/system/rd450x-fan.service
use_systemd() { [ "${RD450X_FAN_NO_SYSTEMD:-0}" != 1 ]; }

# Язык: как в lib/i18n.sh. Выбранный передаётся программе, которую запускает установщик,
# и записывается в настройки, чтобы журнал службы был на том же языке.
conf_lang=$(sed -n 's/^MSG_LANG=["]*\([a-z]*\).*/\1/p' "$CONF" 2>/dev/null | tail -1 || true)
case ${RD450X_FAN_LANG:-${conf_lang:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}} in
ru* | RU*) L=ru ;;
*) L=en ;;
esac
export RD450X_FAN_LANG=$L
# m <английский> <русский> — строка на выбранном языке.
m() { if [ "$L" = ru ]; then printf '%s' "$2"; else printf '%s' "$1"; fi; }

say() { printf '\n\033[1;32m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m%s\033[0m %s\n' "$(m Warning: Внимание:)" "$*" >&2; }
die() { printf '\033[1;31m%s\033[0m %s\n' "$(m Error: Ошибка:)" "$*" >&2; exit 1; }

[ -n "$ROOT" ] || [ "$(id -u)" = 0 ] || die "$(m 'run as root' 'запустите от root')"

uninstall() {
	if use_systemd && systemctl list-unit-files rd450x-fan.service >/dev/null 2>&1; then
		say "$(m 'Stopping the service (fans go back to 100%)' 'Останавливаю службу (вентиляторы вернутся на 100%)')"
		systemctl disable --now rd450x-fan.service >/dev/null 2>&1 || true
	fi
	if [ -r "$LIB/thresholds.sh" ] && grep -q '^WARN_ORIG=' "$CONF" 2>/dev/null; then
		say "$(m 'Restoring BMC thresholds' 'Возвращаю пороги BMC')"
		# shellcheck source=/dev/null
		(. "$LIB/i18n.sh" && . "$LIB/thresholds.sh" && warn_restore "$CONF") || warn "$(m 'could not restore BMC thresholds' 'пороги BMC вернуть не удалось')"
	fi
	rm -f "$BIN" "$UNIT"
	rm -rf "$LIB"
	use_systemd && systemctl daemon-reload
	if [ "$1" = purge ]; then
		rm -f "$CONF" "$CONF.new"
		say "$(m 'Removed together with the settings' 'Удалено вместе с настройками')"
	else
		say "$(m "Removed; settings kept in $CONF" "Удалено; настройки остались в $CONF")"
	fi
}

case $MODE in
install) ;;
--uninstall) uninstall keep; exit 0 ;;
--purge) uninstall purge; exit 0 ;;
*) die "$(m "unknown option $MODE (available: --uninstall, --purge)" "неизвестный параметр $MODE (есть --uninstall и --purge)")" ;;
esac

# Плата. Команда скорости — OEM-команда Lenovo; на других платах она может значить что угодно.
board=$(cat "$DMI" 2>/dev/null || true)
if [[ $board != *RD450X* ]]; then
	b=${board:-$(m unknown неизвестно)}
	[ "${RD450X_FAN_FORCE:-0}" = 1 ] ||
		die "$(m "the board is \"$b\", not RD450X. If you are sure, set RD450X_FAN_FORCE=1" "плата «$b», а не RD450X. Если уверены — RD450X_FAN_FORCE=1")"
	warn "$(m "the board is \"$b\", installing because RD450X_FAN_FORCE=1" "плата «$b», ставлю по RD450X_FAN_FORCE=1")"
fi

# Пакеты: ipmitool и smartmontools.
if [ "${RD450X_FAN_NO_DEPS:-0}" != 1 ]; then
	need=()
	command -v ipmitool >/dev/null || need+=(ipmitool)
	command -v smartctl >/dev/null || need+=(smartmontools)
	if [ ${#need[@]} -gt 0 ]; then
		say "$(m "Installing packages: ${need[*]}" "Ставлю пакеты: ${need[*]}")"
		if command -v apt-get >/dev/null; then
			export DEBIAN_FRONTEND=noninteractive LC_ALL=C.UTF-8
			apt-get update -qq && apt-get install -y -qq "${need[@]}" >/dev/null
		elif command -v dnf >/dev/null; then
			dnf install -y -q "${need[@]}" >/dev/null
		elif command -v pacman >/dev/null; then
			pacman -Sy --noconfirm --needed "${need[@]}" >/dev/null
		else
			die "$(m "don't know how to install ${need[*]} on this system: install it yourself and run again" "не знаю, как поставить ${need[*]} в этой системе: поставьте сами и запустите снова")"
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
	say "$(m 'Downloading the latest release' 'Скачиваю последний выпуск')"
	curl -fsSL "$REPO/releases/latest/download/$ASSET" -o "$work/$ASSET"
	if curl -fsSL "$REPO/releases/latest/download/$ASSET.sha256" -o "$work/$ASSET.sha256" 2>/dev/null; then
		(cd "$work" && sha256sum -c --quiet "$ASSET.sha256") || die "$(m 'archive checksum does not match' 'контрольная сумма архива не сошлась')"
	fi
	tar -xzf "$work/$ASSET" -C "$work"
	src=$work/rd450x-fan
fi
for f in bin/rd450x-fan lib/i18n.sh lib/control.sh lib/sensors.sh lib/bmc.sh lib/fans.sh lib/calibrate.sh lib/thresholds.sh \
	etc/rd450x-fan.default systemd/rd450x-fan.service; do
	[ -f "$src/$f" ] || die "$(m "the release has no $f" "в выпуске нет $f")"
done

# Тесты логики на этой машине: та же bash, awk и coreutils, что будут у службы.
if [ "${RD450X_FAN_NO_TESTS:-0}" != 1 ] && [ -x "$src/tests/run.sh" ]; then
	say "$(m 'Running tests' 'Прогоняю тесты')"
	if ! "$src/tests/run.sh" >"$work/tests.log" 2>&1; then
		grep -E 'FAIL|проверок' "$work/tests.log" >&2 || tail -20 "$work/tests.log" >&2
		die "$(m 'tests failed on this system: nothing installed' 'тесты не прошли на этой системе: ничего не установлено')"
	fi
	tail -1 "$work/tests.log"
fi

say "$(m 'Copying files' 'Копирую файлы')"
install -d "$LIB" "$(dirname "$BIN")" "$(dirname "$CONF")" "$(dirname "$UNIT")"
install -m 0644 "$src"/lib/*.sh "$LIB/"
install -m 0755 "$src/bin/rd450x-fan" "$BIN"
install -m 0644 "$src/systemd/rd450x-fan.service" "$UNIT"
first=1
if [ -f "$CONF" ]; then
	first=0
	install -m 0644 "$src/etc/rd450x-fan.default" "$CONF.new"
	m "settings in $CONF kept as they are; new defaults are in $CONF.new" "настройки $CONF оставлены как есть; новые значения по умолчанию — в $CONF.new"
	echo
else
	install -m 0644 "$src/etc/rd450x-fan.default" "$CONF"
fi
grep -q '^MSG_LANG=' "$CONF" || echo "MSG_LANG=$L" >>"$CONF"

if use_systemd; then
	systemctl daemon-reload
	say "$(m 'Checking the connection to the BMC' 'Проверяю связь с BMC')"
	if ! RD450X_FAN_LIB=$LIB "$BIN" status; then
		die "$(m 'the BMC does not respond over local IPMI (/dev/ipmi0). The service is not enabled: the BMC still controls the fans' 'BMC не отвечает по локальному IPMI (/dev/ipmi0). Служба не включена: вентиляторы остались под управлением BMC')"
	fi
	cal=${RD450X_FAN_CALIBRATE:-}
	[ -z "$cal" ] && { [ "$first" = 1 ] || ! grep -q '^CALIBRATED=' "$CONF"; } && cal=1
	if [ "$cal" = 1 ]; then
		say "$(m 'Finding the minimum speed for these fans (about two minutes, it will be loud)' 'Подбираю минимальную скорость под эти вентиляторы (около двух минут, будет шумно)')"
		rc=0
		RD450X_FAN_LIB=$LIB "$BIN" calibrate || rc=$?
		case $rc in
		0) ;;
		4) warn "$(m 'calibration stopped: too hot or the BMC did not respond. Keeping MIN_PCT from the settings; to retry: rd450x-fan calibrate' 'подбор прерван: горячо или BMC не ответил. Оставляю MIN_PCT из настроек, повторить: rd450x-fan calibrate')" ;;
		*)
			systemctl disable --now rd450x-fan.service >/dev/null 2>&1 || true
			"$BIN" set 100 >/dev/null 2>&1 || true
			die "$(m "calibration failed (code $rc). The service is not enabled, the BMC controls the fans" "подбор не удался (код $rc). Служба не включена, вентиляторами управляет BMC")"
			;;
		esac
	fi
	# Пороги BMC — один раз после обновления, если подбор их ещё не проверял.
	if [ "$cal" != 1 ] && ! grep -q '^WARN_CHECKED=' "$CONF" && ! grep -q '^WARN_ADJUST=0' "$CONF"; then
		say "$(m 'Checking the BMC warning threshold at the minimum speed' 'Проверяю предупредительный порог BMC на минимальной скорости')"
		RD450X_FAN_LIB=$LIB "$BIN" thresholds || warn "$(m 'thresholds not checked; to retry: rd450x-fan thresholds' 'пороги не проверены, повторить: rd450x-fan thresholds')"
	fi

	say "$(m 'Enabling the service' 'Включаю службу')"
	systemctl enable rd450x-fan.service >/dev/null 2>&1
	systemctl restart rd450x-fan.service
	sleep 3
	systemctl is-active --quiet rd450x-fan.service || die "$(m 'the service did not start: journalctl -u rd450x-fan' 'служба не запустилась: journalctl -u rd450x-fan')"
fi

say "$(m Done: Готово:) $(RD450X_FAN_LIB=$LIB "$BIN" version 2>/dev/null || echo rd450x-fan)"
if [ "$L" = ru ]; then
	echo "  состояние:  rd450x-fan status"
	echo "  подбор:     rd450x-fan calibrate"
	echo "  журнал:     journalctl -u rd450x-fan -f"
	echo "  настройки:  $CONF (после правки systemctl restart rd450x-fan)"
	echo "  удалить:    bash install.sh --uninstall"
else
	echo "  status:     rd450x-fan status"
	echo "  calibrate:  rd450x-fan calibrate"
	echo "  log:        journalctl -u rd450x-fan -f"
	echo "  settings:   $CONF (then systemctl restart rd450x-fan)"
	echo "  uninstall:  bash install.sh --uninstall"
fi
echo
m "  If rd450x-fan saved you time: https://ko-fi.com/jeekkaaaa" "  Если rd450x-fan пригодился: https://ko-fi.com/jeekkaaaa"
echo
