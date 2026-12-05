# Чтение температур: процессоры — с BMC по IPMI, диски — по SMART.

# cpu_max → самая горячая из датчиков CPU_SENSORS (по умолчанию CPU1 Temp и CPU2 Temp);
# код 1, если BMC не ответил или какой-то датчик не дал числа.
cpu_max() {
	local out names=() s t m=-1
	IFS=',' read -r -a names <<<"${CPU_SENSORS:-CPU1 Temp,CPU2 Temp}"
	out=$(ipmitool sensor reading "${names[@]}" 2>/dev/null) || return 1
	for s in "${names[@]}"; do
		t=$(awk -F'|' -v n="$s" '{k=$1; gsub(/^ +| +$/, "", k)} k == n {gsub(/ /, "", $2); print $2}' <<<"$out")
		[[ $t =~ ^[0-9]+$ ]] || return 1
		[ "$t" -gt "$m" ] && m=$t
	done
	echo "$m"
}

# disk_max → самый горячий диск по SMART, 0 — если дисков с датчиком нет.
# Спящие диски не будим (-n standby). Список устройств — в DISKS (маски через пробел).
disk_max() {
	local d t m=0
	for d in ${DISKS:-/dev/sd? /dev/nvme?}; do
		[ -e "$d" ] || continue
		t=$(smartctl -n standby -A "$d" 2>/dev/null | awk '
			/Temperature_Celsius|Airflow_Temperature_Cel/ {print $10; exit}
			/^Temperature:/ {print $2; exit}')
		[[ $t =~ ^[0-9]+$ ]] && [ "$t" -gt "$m" ] && m=$t
	done
	echo "$m"
}
