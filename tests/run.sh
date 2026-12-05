#!/usr/bin/env bash
# Тесты rd450x-fan без железа: ipmitool и smartctl подменяются заглушками из tests/mocks.
#   tests/run.sh
set -u
cd "$(dirname "$0")/.."
REPO=$PWD
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
export PATH="$REPO/tests/mocks:$PATH" MOCK_LOG=$T/ipmi.log
pass=0 fail=0

ok() { pass=$((pass + 1)); }
bad() { fail=$((fail + 1)); printf '  \033[31mFAIL\033[0m %s\n' "$*"; }
eq() { # eq <название> <ожидание> <факт>
	if [ "$2" = "$3" ]; then ok; else bad "$1: ждали «$2», получили «$3»"; fi
}
has() { # has <название> <подстрока> <текст>
	if [[ $3 == *"$2"* ]]; then ok; else bad "$1: нет «$2» в «$3»"; fi
}
section() { printf '%s\n' "$*"; }

# shellcheck source=/dev/null
. lib/control.sh
# shellcheck source=/dev/null
. lib/sensors.sh
# shellcheck source=/dev/null
. lib/bmc.sh

section "кривая"
eq "ниже порога" 20 "$(curve 40 60 80 20 100)"
eq "на нижнем пороге" 20 "$(curve 60 60 80 20 100)"
eq "середина" 60 "$(curve 70 60 80 20 100)"
eq "на верхнем пороге" 100 "$(curve 80 60 80 20 100)"
eq "выше порога" 100 "$(curve 95 60 80 20 100)"

section "нужная скорость"
CPU_LOW=60 CPU_HIGH=80 HDD_LOW=56 HDD_HIGH=60 MIN_PCT=20 MAX_PCT=100
eq "всё холодное" 20 "$(target 50 54)"
eq "решают диски" 60 "$(target 50 58)"
eq "решают процессоры" 60 "$(target 70 50)"
eq "горячий диск" 100 "$(target 50 61)"

section "решение о команде"
HOLD=180 STEP=5 RESEND=300
eq "первый запуск" "set -1" "$(decide -1 20 -1 0 0)"
eq "вверх сразу" "set -1" "$(decide 20 40 -1 100 90)"
eq "вниз — начало ожидания" "keep 100" "$(decide 40 20 -1 100 90)"
eq "вниз — ещё рано" "keep 100" "$(decide 40 20 100 250 90)"
eq "вниз — пора" "set -1" "$(decide 40 20 100 280 90)"
eq "вниз меньше шага" "keep 100" "$(decide 40 37 100 400 390)"
eq "нагрев сбрасывает ожидание" "keep -1" "$(decide 40 40 100 200 190)"
eq "повтор после RESEND" "resend -1" "$(decide 20 20 -1 400 90)"
eq "повтор не мешает ожиданию" "resend 300" "$(decide 40 20 300 400 90)"

section "команда BMC"
eq "50% в hex" 0x32 "$(pct_hex 50)"
eq "100% в hex" 0x64 "$(pct_hex 100)"
eq "больше 100 обрезается" 0x64 "$(pct_hex 150)"
eq "меньше 0 обрезается" 0x00 "$(pct_hex -5)"
: >"$MOCK_LOG"
fan_set 35
eq "байты команды" "raw 0x2e 0x30 00 00 0x23" "$(cat "$MOCK_LOG")"
: >"$MOCK_LOG"
FAN_RAW="0x30 0x30 0x02 0xff" fan_set 50
eq "свой префикс из настроек" "raw 0x30 0x30 0x02 0xff 0x32" "$(cat "$MOCK_LOG")"

section "датчики процессоров"
eq "наибольшая из двух" 61 "$(MOCK_CPU1=55 MOCK_CPU2=61 cpu_max)"
MOCK_IPMI_FAIL=1 cpu_max >/dev/null && bad "BMC молчит — должна быть ошибка" || ok
MOCK_CPU1=na cpu_max >/dev/null && bad "не число — должна быть ошибка" || ok

section "датчики дисков"
mkdir -p "$T/dev"
echo "sata 54" >"$T/dev/sda"
echo "sata 47" >"$T/dev/sdb"
echo "nvme 43" >"$T/dev/nvme0"
echo "sleep" >"$T/dev/sdc"
eq "самый горячий" 54 "$(DISKS="$T/dev/sd? $T/dev/nvme?" disk_max)"
eq "NVMe" 43 "$(DISKS="$T/dev/nvme0" disk_max)"
eq "спящий не считается" 0 "$(DISKS="$T/dev/sdc" disk_max)"
eq "нет дисков" 0 "$(DISKS="$T/nope/sd?" disk_max)"

section "программа"
cat >"$T/conf" <<EOF
DISKS="$T/dev/sda"
INTERVAL=0.2
EOF
run_bin() { RD450X_FAN_LIB=$REPO/lib RD450X_FAN_CONF=$T/conf bin/rd450x-fan "$@"; }
out=$(MOCK_CPU1=50 MOCK_CPU2=49 run_bin status)
has "status: процессоры" "процессоры: 50 °C" "$out"
has "status: диски" "диски:      54 °C" "$out"
has "status: скорость" "скорость:   20%" "$out"
run_bin set 150 >/dev/null 2>&1 && bad "set 150 должен отказать" || ok
: >"$MOCK_LOG"
run_bin set 40 >/dev/null
eq "set 40" "raw 0x2e 0x30 00 00 0x28" "$(cat "$MOCK_LOG")"
eq "version" "rd450x-fan dev" "$(run_bin version)"

section "служба: работа и остановка"
: >"$MOCK_LOG"
MOCK_CPU1=50 MOCK_CPU2=49 RD450X_FAN_LIB=$REPO/lib RD450X_FAN_CONF=$T/conf bin/rd450x-fan run >"$T/run.out" 2>&1 &
pid=$!
sleep 1
kill -TERM $pid
wait $pid 2>/dev/null
raws=$(grep '^raw' "$MOCK_LOG")
eq "первой ставит 20%" "raw 0x2e 0x30 00 00 0x14" "$(head -1 <<<"$raws")"
eq "при остановке 100%" "raw 0x2e 0x30 00 00 0x64" "$(tail -1 <<<"$raws")"
eq "не дёргает BMC без причины" 2 "$(wc -l <<<"$raws" | tr -d ' ')"
has "журнал остановки" "вентиляторы 100%" "$(cat "$T/run.out")"

section "служба: датчики не читаются"
: >"$MOCK_LOG"
MOCK_CPU1=na RD450X_FAN_LIB=$REPO/lib RD450X_FAN_CONF=$T/conf bin/rd450x-fan run >"$T/run.out" 2>&1 &
pid=$!
sleep 0.7
kill -TERM $pid
wait $pid 2>/dev/null
eq "сразу 100%" "raw 0x2e 0x30 00 00 0x64" "$(grep '^raw' "$MOCK_LOG" | head -1)"
has "журнал ошибки" "датчики не читаются" "$(cat "$T/run.out")"

section "установщик"
R=$T/root
mkdir -p "$R"
echo RD450X >"$T/board"
echo "ThinkSystem SR650" >"$T/board-other"
inst() { RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 bash "$@"; }
inst install.sh >"$T/inst.out" 2>&1 || bad "установка из клона: $(tail -3 "$T/inst.out")"
for f in usr/local/sbin/rd450x-fan usr/local/lib/rd450x-fan/control.sh usr/local/lib/rd450x-fan/sensors.sh \
	usr/local/lib/rd450x-fan/bmc.sh etc/default/rd450x-fan etc/systemd/system/rd450x-fan.service; do
	[ -f "$R/$f" ] && ok || bad "нет $f"
done
[ -x "$R/usr/local/sbin/rd450x-fan" ] && ok || bad "программа не исполняемая"
echo "MIN_PCT=33" >>"$R/etc/default/rd450x-fan"
inst install.sh >"$T/inst.out" 2>&1 || bad "повторная установка"
has "обновление не трогает настройки" "MIN_PCT=33" "$(cat "$R/etc/default/rd450x-fan")"
[ -f "$R/etc/default/rd450x-fan.new" ] && ok || bad "нет rd450x-fan.new"
RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board-other RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash install.sh >"$T/inst.out" 2>&1 && bad "чужая плата должна отказать" || ok
has "понятная причина отказа" "а не RD450X" "$(cat "$T/inst.out")"
RD450X_FAN_FORCE=1 RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board-other RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash install.sh >"$T/inst.out" 2>&1 && ok || bad "RD450X_FAN_FORCE=1 должен ставить"
inst install.sh --uninstall >"$T/inst.out" 2>&1 || bad "удаление"
[ ! -e "$R/usr/local/sbin/rd450x-fan" ] && [ ! -e "$R/usr/local/lib/rd450x-fan" ] && ok || bad "файлы не удалены"
[ -f "$R/etc/default/rd450x-fan" ] && ok || bad "--uninstall удалил настройки"
inst install.sh --purge >"$T/inst.out" 2>&1 || bad "полное удаление"
[ ! -e "$R/etc/default/rd450x-fan" ] && ok || bad "--purge не удалил настройки"

section "установщик: из архива выпуска"
scripts/build.sh v9.9.9 >/dev/null
rm -rf "$R" && mkdir -p "$R"
(cd "$T" && RD450X_FAN_TARBALL=$REPO/dist/rd450x-fan.tar.gz inst "$REPO/dist/install.sh") >"$T/inst.out" 2>&1 ||
	bad "установка из архива: $(tail -3 "$T/inst.out")"
eq "версия из архива" "rd450x-fan v9.9.9" "$(RD450X_FAN_LIB=$R/usr/local/lib/rd450x-fan "$R/usr/local/sbin/rd450x-fan" version)"
rm -rf dist

echo
if [ "$fail" -eq 0 ]; then
	printf '\033[32mвсе %d проверок прошли\033[0m\n' "$pass"
else
	printf '\033[31m%d из %d проверок не прошли\033[0m\n' "$fail" $((pass + fail))
	exit 1
fi
