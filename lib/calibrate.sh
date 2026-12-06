# Подбор минимальной скорости под вентиляторы конкретного сервера.
# Нужны lib/fans.sh, lib/bmc.sh, lib/sensors.sh, lib/thresholds.sh.

CAL_STEPS=${CAL_STEPS:-100 70 50 40 30 25 20 15 10}
CAL_SETTLE=${CAL_SETTLE:-10}       # секунд на то, чтобы обороты устоялись
CAL_MIN_RPM=${CAL_MIN_RPM:-400}    # ниже — вентилятор считается остановившимся
CAL_MARGIN=${CAL_MARGIN:-5}        # запас к найденному минимуму, %
CAL_WORKS=${CAL_WORKS:-85}         # на 50% обороты должны быть ниже стольких % от 100%

# pick_min <замеры «проценты:наименьшие_обороты» по убыванию> <порог об/мин> <запас>
# → минимальная скорость с запасом; шаги идут сверху вниз до первого, где вентилятор встал.
# Код 1, если даже первый шаг не прошёл.
pick_min() {
	local m ok="" p r
	for m in $1; do
		p=${m%%:*} r=${m##*:}
		[ "$r" -ge "$2" ] || break
		ok=$p
	done
	[ -n "$ok" ] || return 1
	p=$((ok + $3))
	[ "$p" -gt 100 ] && p=100
	echo "$p"
}

# command_works <обороты на 100%> <обороты на 50%> — код 0, если команда скорости действует.
command_works() {
	[ "$1" -gt 0 ] && [ $(($2 * 100)) -lt $(($1 * CAL_WORKS)) ]
}

# conf_set <файл> <ключ> <значение> — заменить строку KEY=… или дописать её.
conf_set() {
	if grep -q "^$2=" "$1" 2>/dev/null; then
		sed -i "s|^$2=.*|$2=$3|" "$1"
	else
		echo "$2=$3" >>"$1"
	fi
}

# cal_guard — код 1, если процессор или диск дошли до верхнего порога или BMC молчит.
cal_guard() {
	local cpu hdd
	cpu=$(cpu_max) || return 1
	hdd=$(disk_max)
	[ "$cpu" -lt "$CPU_HIGH" ] && [ "$hdd" -lt "$HDD_HIGH" ]
}

# cal_measure <проценты> <имена вентиляторов> → наименьшие обороты после паузы (из двух замеров).
cal_measure() {
	local a b
	fan_set "$1" || return 1
	sleep "$CAL_SETTLE"
	a=$(fan_min_of "$(fan_rpms)" "$2")
	sleep $((CAL_SETTLE / 3))
	b=$(fan_min_of "$(fan_rpms)" "$2")
	echo $((a < b ? a : b))
}

# calibrate <файл настроек> — подбор; печатает ход, пишет MIN_PCT в настройки.
# Коды: 0 — готово, 2 — вентиляторов не видно, 3 — команда скорости не действует,
#       4 — перегрев или BMC молчит (вентиляторы оставлены на 100%).
calibrate() {
	local conf=$1 all names rpm100 rpm p r res="" min
	fan_set 100 || { echo "BMC не принял команду скорости"; return 3; }
	sleep "$CAL_SETTLE"
	all=$(fan_rpms) || { echo "BMC не отдаёт обороты"; return 4; }
	names=$(awk -F'|' '$2 > 0 {printf "%s%s", s, $1; s = ","}' <<<"$all")
	[ -n "$names" ] || { echo "в BMC не видно вращающихся вентиляторов"; return 2; }
	echo "вентиляторы: ${names//,/, }"
	rpm100=$(fan_min_of "$all" "$names")
	echo "  100%: $rpm100 об/мин"
	res="100:$rpm100"
	for p in $CAL_STEPS; do
		[ "$p" = 100 ] && continue
		cal_guard || { fan_set 100; echo "горячо или BMC молчит — подбор прерван, вентиляторы 100%"; return 4; }
		r=$(cal_measure "$p" "$names") || { fan_set 100; echo "BMC не принял команду"; return 3; }
		echo "  $p%: $r об/мин"
		res="$res $p:$r"
		if [ "$p" = 50 ] && ! command_works "$rpm100" "$r"; then
			fan_set 100
			echo "на 50% обороты почти как на 100%: команда скорости на этой плате не действует"
			return 3
		fi
		[ "$r" -ge "$CAL_MIN_RPM" ] || break
	done
	min=$(pick_min "$res" "$CAL_MIN_RPM" "$CAL_MARGIN") || { fan_set 100; echo "вентиляторы не держат обороты"; return 2; }
	fan_set "$min"
	conf_set "$conf" MIN_PCT "$min"
	conf_set "$conf" CALIBRATED "\"$(date +%F) $res\""
	echo "минимальная скорость: $min% (записано в $conf)"
	sleep "$CAL_SETTLE"
	warn_fit "$conf" "$names"
}

# warn_fit <файл настроек> <имена> — замерить обороты на текущей скорости и подогнать пороги BMC.
warn_fit() {
	local low
	[ "$WARN_ADJUST" = 1 ] || return 0
	low=$(fan_rpms_low "$2") || { echo "BMC не отдал обороты: пороги не проверены"; return 0; }
	warn_adjust "$1" "$low"
	conf_set "$1" WARN_CHECKED "$(date +%F)"
}
