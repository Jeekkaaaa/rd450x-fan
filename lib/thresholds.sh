# Предупредительный порог оборотов в BMC под минимальную скорость.
# На минимальной скорости обороты могут стоять ровно на заводском пороге BMC (на RD450X — 820
# об/мин при 15%). BMC пишет тревогу, когда показание не выше порога, а датчик меряет ступенями
# по 82 об/мин: журнал BMC заполняется парами «ниже порога — снова в норме». Поэтому после
# подбора предупредительный порог (Lower Non-Critical) опускается до WARN_RATIO % от оборотов
# на минимуме. Аварийный порог (Lower Critical) не трогается: остановку вентилятора BMC заметит.
# Прежние значения записываются в WARN_ORIG и возвращаются при удалении.
# Нужны lib/fans.sh и conf_set из lib/calibrate.sh.

WARN_ADJUST=${WARN_ADJUST:-1}   # 0 — пороги BMC не трогать
WARN_RATIO=${WARN_RATIO:-80}    # порог — столько % от оборотов на минимальной скорости

# fan_limits <датчик> → «<предупредительный> <аварийный>» целыми числами, «-» вместо неизвестного.
fan_limits() {
	ipmitool sensor get "$1" 2>/dev/null | awk -F: '
		function num(v) { gsub(/ /, "", v); return v ~ /^[0-9.]+$/ ? int(v) : "-" }
		/Lower Non-Critical/ { lnc = num($2) }
		/Lower Critical/ { lc = num($2) }
		END { print (lnc == "" ? "-" : lnc), (lc == "" ? "-" : lc) }'
}

# warn_target <обороты> <предупредительный> <аварийный> → новый предупредительный порог.
# Код 1 — менять не нужно, 2 — некуда: новый порог вышел бы не выше аварийного.
warn_target() {
	local rpm=$1 lnc=$2 lc=$3 want
	[ "$lnc" = - ] && return 1
	want=$((rpm * WARN_RATIO / 100))
	[ "$lnc" -le "$want" ] && return 1
	[ "$lc" != - ] && [ "$want" -le "$lc" ] && return 2
	echo "$want"
}

# warn_orig_has <список> <датчик> — код 0, если прежний порог датчика уже записан.
warn_orig_has() {
	case ";$1;" in *";$2="*) return 0 ;; esac
	return 1
}

# warn_adjust <файл настроек> <обороты «имя|об/мин» на минимальной скорости>
# Опускает предупредительный порог там, где обороты к нему ближе WARN_RATIO %. Печатает, что сделал.
warn_adjust() {
	local conf=$1 name rpm lnc lc want rc orig
	[ "$WARN_ADJUST" = 1 ] || return 0
	orig=$(sed -n 's/^WARN_ORIG="\(.*\)"$/\1/p' "$conf" 2>/dev/null)
	while IFS='|' read -r name rpm; do
		[ -n "$name" ] && [ "${rpm:-0}" -gt 0 ] || continue
		read -r lnc lc <<<"$(fan_limits "$name")"
		rc=0
		want=$(warn_target "$rpm" "$lnc" "$lc") || rc=$?
		case $rc in
		1) continue ;;
		2)
			echo "  $name: $rpm об/мин на минимуме слишком близко к аварийному порогу $lc, порог не меняю"
			continue
			;;
		esac
		if ! ipmitool sensor thresh "$name" lnc "$want" >/dev/null 2>&1; then
			echo "  $name: BMC не принял порог $want"
			continue
		fi
		warn_orig_has "$orig" "$name" || orig="${orig:+$orig;}$name=$lnc"
		echo "  $name: предупредительный порог $lnc → $want об/мин (на минимуме $rpm)"
	done <<<"$2"
	[ -n "$orig" ] && conf_set "$conf" WARN_ORIG "\"$orig\""
	return 0
}

# warn_restore <файл настроек> — вернуть пороги из WARN_ORIG и убрать запись.
warn_restore() {
	local conf=$1 orig item
	orig=$(sed -n 's/^WARN_ORIG="\(.*\)"$/\1/p' "$conf" 2>/dev/null)
	[ -n "$orig" ] || return 0
	IFS=';' read -r -a items <<<"$orig"
	for item in "${items[@]}"; do
		ipmitool sensor thresh "${item%=*}" lnc "${item##*=}" >/dev/null 2>&1 &&
			echo "  ${item%=*}: предупредительный порог возвращён на ${item##*=}"
	done
	sed -i '/^WARN_ORIG=/d' "$conf"
}

# fan_rpms_low <имена через запятую> → «имя|об/мин» для этих вентиляторов, наименьшее из двух замеров.
fan_rpms_low() {
	local a b
	a=$(fan_rpms) || return 1
	sleep $((CAL_SETTLE / 3))
	b=$(fan_rpms) || return 1
	awk -F'|' -v names="$1" '
		BEGIN { k = split(names, w, ","); for (i = 1; i <= k; i++) want[w[i]] = 1 }
		($1 in want) { if (!($1 in m) || $2 + 0 < m[$1]) m[$1] = $2 + 0; if (!($1 in seen)) { seen[$1] = 1; order[++n] = $1 } }
		END { for (i = 1; i <= n; i++) print order[i] "|" m[order[i]] }' <<<"$a
$b"
}
