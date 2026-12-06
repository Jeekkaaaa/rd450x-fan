#!/usr/bin/env bash
# Тесты rd450x-fan без железа: ipmitool и smartctl подменяются заглушками из tests/mocks.
#   tests/run.sh
set -u
cd "$(dirname "$0")/.."
REPO=$PWD
# Тесты не зависят от окружения: переменные установщика и программы сбрасываются.
unset RD450X_FAN_TARBALL RD450X_FAN_REPO RD450X_FAN_FORCE RD450X_FAN_ROOT RD450X_FAN_DMI \
	RD450X_FAN_NO_DEPS RD450X_FAN_NO_SYSTEMD RD450X_FAN_NO_TESTS RD450X_FAN_CALIBRATE \
	RD450X_FAN_LIB RD450X_FAN_CONF MSG_LANG
# Проверки ниже сверяют русские сообщения; английские — в разделе «язык».
export RD450X_FAN_LANG=ru
# Установщик сам гоняет тесты; вложенный прогон не повторяет раздел, который запускает установщик с тестами.
NESTED=${RD450X_FAN_TESTING:-0}
export RD450X_FAN_TESTING=1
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
. lib/i18n.sh
# shellcheck source=/dev/null
. lib/control.sh
# shellcheck source=/dev/null
. lib/sensors.sh
# shellcheck source=/dev/null
. lib/bmc.sh
# shellcheck source=/dev/null
. lib/fans.sh
# shellcheck source=/dev/null
. lib/calibrate.sh
# shellcheck source=/dev/null
. lib/thresholds.sh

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
RETRY_DELAY=0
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
has "version" "rd450x-fan " "$(run_bin version)"

section "язык"
eq "по локали: русская" ru "$(RD450X_FAN_LANG= MSG_LANG= LC_ALL= LC_MESSAGES= LANG=ru_RU.UTF-8 msg_lang)"
eq "по локали: английская" en "$(RD450X_FAN_LANG= MSG_LANG= LC_ALL= LC_MESSAGES= LANG=en_US.UTF-8 msg_lang)"
eq "без локали — английский" en "$(RD450X_FAN_LANG= MSG_LANG= LC_ALL= LC_MESSAGES= LANG= msg_lang)"
eq "LC_ALL важнее LANG" en "$(RD450X_FAN_LANG= MSG_LANG= LC_ALL=C.UTF-8 LANG=ru_RU.UTF-8 msg_lang)"
eq "настройка важнее локали" ru "$(RD450X_FAN_LANG= MSG_LANG=ru LANG=en_US.UTF-8 msg_lang)"
eq "переменная важнее настройки" en "$(RD450X_FAN_LANG=en MSG_LANG=ru msg_lang)"
for k in "${!MSG_RU[@]}"; do [ -n "${MSG_EN[$k]:-}" ] || bad "нет английской строки $k"; done
for k in "${!MSG_EN[@]}"; do [ -n "${MSG_RU[$k]:-}" ] || bad "нет русской строки $k"; done
for k in "${!MSG_EN[@]}"; do
	[ "$(tr -cd % <<<"${MSG_EN[$k]}" | wc -c)" = "$(tr -cd % <<<"${MSG_RU[$k]}" | wc -c)" ] || bad "разное число % в $k"
done
eq "неизвестный ключ как есть" "no_such_key" "$(msg no_such_key)"
out=$(MOCK_CPU1=50 MOCK_CPU2=49 RD450X_FAN_LANG=en run_bin status)
has "status по-английски" "CPUs:  50 °C (curve 60..80 °C)" "$out"
has "проценты по-английски" "speed: 20% (limits 20..100%)" "$out"
echo 'MSG_LANG=en' >>"$T/conf"
has "MSG_LANG из настроек" "disks: 54 °C" "$(MOCK_CPU1=50 MOCK_CPU2=49 RD450X_FAN_LANG= run_bin status)"
sed -i '/^MSG_LANG=/d' "$T/conf"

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

svc_run() { # svc_run <секунд> <переменные…> — запустить службу, подождать и остановить
	local t=$1 pid
	shift
	: >"$MOCK_LOG"
	env "$@" RD450X_FAN_LIB="$REPO/lib" RD450X_FAN_CONF="$T/conf" bin/rd450x-fan run >"$T/run.out" 2>&1 &
	pid=$!
	sleep "$t"
	kill -TERM $pid
	wait $pid 2>/dev/null
}

section "служба: одиночный сбой датчиков"
echo 2 >"$T/fails"   # один замер: чтение и повтор
svc_run 1 MOCK_FAIL_FILE="$T/fails"
raws=$(grep '^raw' "$MOCK_LOG")
has "сбой записан в журнал" "датчики не ответили (1 из 3)" "$(cat "$T/run.out")"
eq "не ставит 100% до остановки" "raw 0x2e 0x30 00 00 0x14" "$(grep -v 0x64 <<<"$raws" | sort -u)"
eq "100% только при остановке" 1 "$(grep -c 0x64 <<<"$raws")"
echo 1 >"$T/fails"   # провалилось только первое чтение — повтор спасает
svc_run 0.7 MOCK_FAIL_FILE="$T/fails"
has "повтор чтения спасает замер" "→ 20%" "$(cat "$T/run.out")"
[[ "$(cat "$T/run.out")" != *"не ответили"* ]] && ok || bad "повторённое чтение не должно считаться сбоем"

section "служба: датчики не читаются"
svc_run 1.2 MOCK_CPU1=na
raws=$(grep '^raw' "$MOCK_LOG")
eq "первая команда — 100%" "raw 0x2e 0x30 00 00 0x64" "$(head -1 <<<"$raws")"
has "журнал: сбои по счёту" "датчики не ответили (2 из 3)" "$(cat "$T/run.out")"
has "журнал: 100% после трёх" "датчики не читаются 3 раз подряд → 100%" "$(cat "$T/run.out")"

section "служба: датчики вернулись"
echo 6 >"$T/fails"   # три замера подряд мимо, потом норма
printf 'DISKS="%s"\nINTERVAL=0.2\nRETRY_DELAY=0\nHOLD=180\n' "$T/dev/sda" >"$T/conf"
svc_run 1.6 MOCK_FAIL_FILE="$T/fails"
raws=$(grep '^raw' "$MOCK_LOG")
eq "сначала 100%" "raw 0x2e 0x30 00 00 0x64" "$(head -1 <<<"$raws")"
eq "потом сразу 20%, без HOLD" "raw 0x2e 0x30 00 00 0x14" "$(sed -n 2p <<<"$raws")"
has "журнал возврата" "датчики снова читаются" "$(cat "$T/run.out")"
printf 'DISKS="%s"\nINTERVAL=0.2\nRETRY_DELAY=0\n' "$T/dev/sda" >"$T/conf"

section "обороты вентиляторов"
export MOCK_STATE=$T/state
echo 100 >"$MOCK_STATE"
rpms=$(fan_rpms)
eq "видны два вращающихся и пустой" "System Fan1|2050 System Fan2|2132 System Fan3|0" "$(tr '\n' ' ' <<<"$rpms" | sed 's/ $//')"
eq "наименьшие среди выбранных" 2050 "$(fan_min_of "$rpms" "System Fan1,System Fan2")"
eq "чужие имена не считаются" 0 "$(fan_min_of "$rpms" "CPU Fan1")"
MOCK_IPMI_FAIL=1 fan_rpms >/dev/null && bad "BMC молчит — должна быть ошибка" || ok

section "подбор: выбор минимума"
eq "до первой остановки" 20 "$(pick_min "100:2050 50:1300 20:820 15:700 10:0" 400 5)"
eq "все шаги прошли" 15 "$(pick_min "100:2050 50:1300 10:600" 400 5)"
eq "порог оборотов" 55 "$(pick_min "100:2050 50:450 40:390" 400 5)"
pick_min "100:300 50:200" 400 5 >/dev/null && bad "ни один шаг не прошёл — должна быть ошибка" || ok
eq "не выше 100" 100 "$(pick_min "100:2050 70:100" 400 5)"
command_works 2050 1300 && ok || bad "1300 из 2050 — команда действует"
command_works 2050 1990 && bad "1990 из 2050 — команда не действует" || ok
command_works 0 0 && bad "нет оборотов — не действует" || ok

section "подбор: прогон на подставной плате"
CAL_SETTLE=0
CPU_HIGH=80 HDD_HIGH=60 DISKS="$T/dev/sda"
cal_run() { # cal_run <переменные…> → код, в $T/cal.out — вывод, в $T/cal.conf — настройки
	printf 'MIN_PCT=20\n' >"$T/cal.conf"
	echo 100 >"$MOCK_STATE"
	rm -rf "$T/limits"
	env MOCK_LIMITS="$T/limits" "$@" bash -c '. lib/i18n.sh; . lib/control.sh; . lib/sensors.sh; . lib/bmc.sh; . lib/fans.sh; . lib/calibrate.sh; . lib/thresholds.sh;
		CPU_HIGH=80 HDD_HIGH=60 CAL_SETTLE=0 calibrate "$0"' "$T/cal.conf" >"$T/cal.out" 2>&1
}
cal_run MOCK_STALL_PCT=12; rc=$?
eq "обычные вентиляторы: код" 0 "$rc"
has "обычные: минимум 15+5" "MIN_PCT=20" "$(cat "$T/cal.conf")"
has "обычные: ход записан" "CALIBRATED=" "$(cat "$T/cal.conf")"
eq "обычные: итоговая скорость" 20 "$(cat "$MOCK_STATE")"
eq "обычные: порог Fan1 под 902 об/мин" 721 "$(cat "$T/limits/System Fan1" 2>/dev/null)"
has "обычные: прежние пороги записаны" 'WARN_ORIG="System Fan1=820;System Fan2=820"' "$(cat "$T/cal.conf")"
has "обычные: пороги проверены" "WARN_CHECKED=" "$(cat "$T/cal.conf")"
cal_run MOCK_STALL_PCT=12 WARN_ADJUST=0
[ ! -d "$T/limits" ] && ok || bad "WARN_ADJUST=0: пороги трогать нельзя"
cal_run MOCK_STALL_PCT=30
has "встают на 25%: минимум 30+5" "MIN_PCT=35" "$(cat "$T/cal.conf")"
cal_run MOCK_RPM_MAX=900
has "медленные вентиляторы: минимум 25+5" "MIN_PCT=30" "$(cat "$T/cal.conf")"
cal_run MOCK_FAN_IGNORE=1; rc=$?
eq "плата не слушается: код" 3 "$rc"
eq "плата не слушается: 100%" 100 "$(cat "$MOCK_STATE")"
has "плата не слушается: настройки не тронуты" "MIN_PCT=20" "$(cat "$T/cal.conf")"
cal_run MOCK_CPU1=85; rc=$?
eq "перегрев: код" 4 "$rc"
eq "перегрев: 100%" 100 "$(cat "$MOCK_STATE")"
cal_run MOCK_RPM_MAX=0; rc=$?
eq "нет вентиляторов: код" 2 "$rc"
unset MOCK_STATE

section "предупредительный порог"
eq "ровно на пороге" 656 "$(warn_target 820 820 492)"
eq "на ступень выше" 721 "$(warn_target 902 820 492)"
warn_target 1200 820 492 >/dev/null; eq "далеко от порога — не трогать" 1 "$?"
warn_target 600 820 492 >/dev/null; eq "упёрлись бы в аварийный" 2 "$?"
warn_target 820 - 492 >/dev/null; eq "порога нет" 1 "$?"
export MOCK_LIMITS=$T/wl
printf 'MIN_PCT=15\n' >"$T/w.conf"
low=$'System Fan1|820\nSystem Fan2|902\nSystem Fan3|0'
out=$(warn_adjust "$T/w.conf" "$low")
has "сказал, что поменял" "System Fan1: предупредительный порог 820 → 656" "$out"
eq "Fan2" 721 "$(cat "$T/wl/System Fan2")"
[ ! -f "$T/wl/System Fan3" ] && ok || bad "стоящий вентилятор не трогать"
has "прежние записаны" 'WARN_ORIG="System Fan1=820;System Fan2=820"' "$(cat "$T/w.conf")"
: >"$MOCK_LOG"
warn_adjust "$T/w.conf" "$low" >/dev/null
grep -q thresh "$MOCK_LOG" && bad "повторный прогон не должен менять пороги" || ok
eq "прежние не перезаписаны" 1 "$(grep -c '^WARN_ORIG="System Fan1=820;System Fan2=820"$' "$T/w.conf")"
out=$(warn_restore "$T/w.conf")
eq "возвращён Fan1" 820 "$(cat "$T/wl/System Fan1")"
eq "возвращён Fan2" 820 "$(cat "$T/wl/System Fan2")"
grep -q '^WARN_ORIG=' "$T/w.conf" && bad "WARN_ORIG должен исчезнуть" || ok
WARN_ADJUST=0 warn_adjust "$T/w.conf" "$low"; [ ! -s "$T/wl/x" ] && ! grep -q WARN_ORIG "$T/w.conf" && ok || bad "WARN_ADJUST=0"
unset MOCK_LIMITS

section "установщик"
R=$T/root
mkdir -p "$R"
echo RD450X >"$T/board"
echo "ThinkSystem SR650" >"$T/board-other"
inst() { RD450X_FAN_NO_TESTS=1 RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 bash "$@"; }
inst install.sh >"$T/inst.out" 2>&1 || bad "установка из клона: $(tail -3 "$T/inst.out")"
has "ссылка на Ko-fi в конце" "ko-fi.com/jeekkaaaa" "$(tail -2 "$T/inst.out")"
for f in usr/local/sbin/rd450x-fan usr/local/lib/rd450x-fan/i18n.sh usr/local/lib/rd450x-fan/control.sh usr/local/lib/rd450x-fan/sensors.sh \
	usr/local/lib/rd450x-fan/bmc.sh usr/local/lib/rd450x-fan/fans.sh usr/local/lib/rd450x-fan/calibrate.sh usr/local/lib/rd450x-fan/thresholds.sh etc/default/rd450x-fan etc/systemd/system/rd450x-fan.service; do
	[ -f "$R/$f" ] && ok || bad "нет $f"
done
[ -x "$R/usr/local/sbin/rd450x-fan" ] && ok || bad "программа не исполняемая"
echo "MIN_PCT=33" >>"$R/etc/default/rd450x-fan"
inst install.sh >"$T/inst.out" 2>&1 || bad "повторная установка"
has "обновление не трогает настройки" "MIN_PCT=33" "$(cat "$R/etc/default/rd450x-fan")"
eq "язык записан один раз" 1 "$(grep -c '^MSG_LANG=ru$' "$R/etc/default/rd450x-fan")"
[ -f "$R/etc/default/rd450x-fan.new" ] && ok || bad "нет rd450x-fan.new"
RD450X_FAN_NO_TESTS=1 RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board-other RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash install.sh >"$T/inst.out" 2>&1 && bad "чужая плата должна отказать" || ok
has "понятная причина отказа" "а не RD450X" "$(cat "$T/inst.out")"
RD450X_FAN_LANG=en RD450X_FAN_NO_TESTS=1 RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board-other RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash install.sh >"$T/inst.out" 2>&1
has "отказ по-английски" "not RD450X" "$(cat "$T/inst.out")"
RD450X_FAN_FORCE=1 RD450X_FAN_NO_TESTS=1 RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board-other RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash install.sh >"$T/inst.out" 2>&1 && ok || bad "RD450X_FAN_FORCE=1 должен ставить"
echo 'WARN_ORIG="System Fan1=820"' >>"$R/etc/default/rd450x-fan"
: >"$MOCK_LOG"
inst install.sh --uninstall >"$T/inst.out" 2>&1 || bad "удаление"
has "удаление возвращает порог" "sensor thresh System Fan1 lnc 820" "$(cat "$MOCK_LOG")"
grep -q '^WARN_ORIG=' "$R/etc/default/rd450x-fan" && bad "после возврата WARN_ORIG остался" || ok
[ ! -e "$R/usr/local/sbin/rd450x-fan" ] && [ ! -e "$R/usr/local/lib/rd450x-fan" ] && ok || bad "файлы не удалены"
[ -f "$R/etc/default/rd450x-fan" ] && ok || bad "--uninstall удалил настройки"
inst install.sh --purge >"$T/inst.out" 2>&1 || bad "полное удаление"
[ ! -e "$R/etc/default/rd450x-fan" ] && ok || bad "--purge не удалил настройки"

if [ "$NESTED" = 0 ]; then
section "установщик: тесты перед установкой"
rm -rf "$R" && mkdir -p "$R"
cp -r "$REPO" "$T/broken"
rm -rf "$T/broken/.git" "$T/broken/dist"
sed -i 's/^\t\techo "\$min"$/\t\techo 999/' "$T/broken/lib/control.sh"
RD450X_FAN_ROOT=$R RD450X_FAN_DMI=$T/board RD450X_FAN_NO_DEPS=1 RD450X_FAN_NO_SYSTEMD=1 \
	bash "$T/broken/install.sh" >"$T/inst.out" 2>&1 && bad "сломанная логика должна остановить установку" || ok
has "причина — тесты" "тесты не прошли" "$(cat "$T/inst.out")"
[ ! -e "$R/usr/local/sbin/rd450x-fan" ] && ok || bad "после проваленных тестов что-то установилось"
fi

if [ -x scripts/build.sh ]; then
section "установщик: из архива выпуска"
scripts/build.sh v9.9.9 >/dev/null
rm -rf "$R" && mkdir -p "$R"
(cd "$T" && RD450X_FAN_TARBALL=$REPO/dist/rd450x-fan.tar.gz inst "$REPO/dist/install.sh") >"$T/inst.out" 2>&1 ||
	bad "установка из архива: $(tail -3 "$T/inst.out")"
eq "версия из архива" "rd450x-fan v9.9.9" "$(RD450X_FAN_LIB=$R/usr/local/lib/rd450x-fan "$R/usr/local/sbin/rd450x-fan" version)"
[ -d "$R/usr/local/lib/rd450x-fan" ] && [ -f "$REPO/dist/rd450x-fan/tests/run.sh" ] && ok || bad "в архиве нет тестов"
rm -rf dist
fi

echo
if [ "$fail" -eq 0 ]; then
	printf '\033[32mвсе %d проверок прошли\033[0m\n' "$pass"
else
	printf '\033[31m%d из %d проверок не прошли\033[0m\n' "$fail" $((pass + fail))
	exit 1
fi
