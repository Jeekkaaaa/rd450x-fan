# Обороты вентиляторов из BMC.

# fan_rpms → строки «<датчик>|<об/мин>» для всех датчиков вентиляторов с показанием в RPM.
# Отключённые датчики (Disabled, No Reading) пропускаются. Код 1, если BMC не ответил.
fan_rpms() {
	local out
	out=$(ipmitool sdr type Fan 2>/dev/null) || return 1
	awk -F'|' '$5 ~ /RPM/ {
		n = $1; gsub(/^ +| +$/, "", n)
		r = $5; gsub(/[^0-9]/, "", r)
		print n "|" r
	}' <<<"$out"
}

# fan_min_of <список «имя|об/мин»> <имена через запятую> → наименьшие обороты среди этих имён.
fan_min_of() {
	awk -F'|' -v names="$2" '
		BEGIN { k = split(names, a, ","); for (i = 1; i <= k; i++) want[a[i]] = 1 }
		($1 in want) { if (m == "" || $2 + 0 < m) m = $2 + 0 }
		END { print (m == "" ? 0 : m) }' <<<"$1"
}
