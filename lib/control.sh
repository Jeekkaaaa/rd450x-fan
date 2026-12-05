# Расчёт скорости вентиляторов: кривая по температуре и решение, отправлять ли команду.
# Только чистые функции: ничего не читают с железа, поэтому покрыты тестами целиком.

# curve <t> <low> <high> <min> <max> → проценты.
# Ниже low — min, выше high — max, между ними — по прямой.
curve() {
	local t=$1 lo=$2 hi=$3 min=$4 max=$5
	if [ "$t" -le "$lo" ]; then
		echo "$min"
	elif [ "$t" -ge "$hi" ]; then
		echo "$max"
	else
		echo $((min + (t - lo) * (max - min) / (hi - lo)))
	fi
}

# target <cpu> <hdd> → нужная скорость: наибольшая из кривых процессоров и дисков.
# Пороги берутся из настроек (CPU_LOW, CPU_HIGH, HDD_LOW, HDD_HIGH, MIN_PCT, MAX_PCT).
target() {
	local a b
	a=$(curve "$1" "$CPU_LOW" "$CPU_HIGH" "$MIN_PCT" "$MAX_PCT")
	b=$(curve "$2" "$HDD_LOW" "$HDD_HIGH" "$MIN_PCT" "$MAX_PCT")
	echo $((a > b ? a : b))
}

# decide <cur> <want> <down_since> <now> <last_sent> → "<действие> <down_since>"
#   действие: set — отправить want; resend — повторить cur; keep — ничего.
# Вверх — сразу. Вниз — только если меньшей скорости хватает HOLD секунд подряд
# и разница не меньше STEP. Раз в RESEND секунд текущая скорость повторяется:
# после сброса BMC сам вернёт вентиляторы на 100%.
decide() {
	local cur=$1 want=$2 since=$3 now=$4 last=$5
	if [ "$want" -lt "$cur" ]; then
		[ "$since" -lt 0 ] && since=$now
	else
		since=-1
	fi
	if [ "$cur" -lt 0 ] || [ "$want" -gt "$cur" ]; then
		echo "set -1"
	elif [ "$since" -ge 0 ] && [ $((now - since)) -ge "$HOLD" ] && [ $((cur - want)) -ge "$STEP" ]; then
		echo "set -1"
	elif [ $((now - last)) -ge "$RESEND" ]; then
		echo "resend $since"
	else
		echo "keep $since"
	fi
}
