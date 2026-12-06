# Сообщения программы на английском и русском.
# Язык: RD450X_FAN_LANG, иначе MSG_LANG из настроек, иначе локаль (LC_ALL, LC_MESSAGES, LANG):
# ru* — русский, всё остальное — английский.
# Строки — форматы printf: %s — подстановка, %% — знак процента.

msg_lang() {
	case ${RD450X_FAN_LANG:-${MSG_LANG:-${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}}} in
	ru* | RU*) echo ru ;;
	*) echo en ;;
	esac
}

declare -gA MSG_EN=(
	[missing_lib]='missing %s'
	[status_bmc_down]='CPUs:  BMC is not responding'
	[status_cpu]='CPUs:  %s °C (curve %s..%s °C)'
	[status_hdd]='disks: %s °C (curve %s..%s °C)'
	[status_speed]='speed: %s%% (limits %s..%s%%)'
	[run_set_fail]='error: BMC rejected speed %s%%'
	[run_stopped]='stopped, fans at 100%%'
	[run_started]='started: CPU %s..%s °C, disks %s..%s °C, %s..%s%%'
	[run_sensors_back]='sensors are back: CPU %s °C, disks %s °C → %s%%'
	[run_set]='CPU %s °C, disks %s °C → %s%%'
	[run_failsafe]='sensors failed %s times in a row → 100%%'
	[run_fail_once]='sensors did not respond (%s of %s), speed unchanged'
	[need_root]='cannot write to %s (run as root)'
	[cal_start]='finding the minimum speed: the fans will change speed for about two minutes'
	[warn_off]='WARN_ADJUST=0: leaving BMC thresholds alone'
	[thr_hot]='too hot or the BMC is silent: cannot measure at the minimum speed, thresholds not checked'
	[thr_check]='checking thresholds at the minimum speed %s%% (about %s seconds)'
	[usage_set]='usage: rd450x-fan set <0-100>'
	[set_ok]='speed %s%%'
	[set_fail]='BMC rejected the command'
	[usage]='usage: rd450x-fan [run|status|set <0-100>|calibrate|thresholds|version]'
	[cal_cmd_rejected]='BMC rejected the speed command'
	[cal_no_rpm]='BMC does not report fan speeds'
	[cal_no_fans]='BMC shows no spinning fans'
	[cal_fans]='fans: %s'
	[cal_step]='  %s%%: %s RPM'
	[cal_hot]='too hot or the BMC is silent: calibration stopped, fans at 100%%'
	[cal_no_effect]='at 50%% the fans spin almost as fast as at 100%%: the speed command has no effect on this board'
	[cal_unstable]='the fans cannot hold their speed'
	[cal_done]='minimum speed: %s%% (saved to %s)'
	[warn_no_rpm]='BMC did not report fan speeds: thresholds not checked'
	[thr_too_close]='  %s: %s RPM at the minimum is too close to the critical threshold %s, leaving it'
	[thr_rejected]='  %s: BMC rejected threshold %s'
	[thr_lowered]='  %s: warning threshold %s → %s RPM (%s at the minimum)'
	[thr_restored]='  %s: warning threshold restored to %s'
)

declare -gA MSG_RU=(
	[missing_lib]='нет %s'
	[status_bmc_down]='процессоры: BMC не отвечает'
	[status_cpu]='процессоры: %s °C (кривая %s..%s °C)'
	[status_hdd]='диски:      %s °C (кривая %s..%s °C)'
	[status_speed]='скорость:   %s%% (пределы %s..%s%%)'
	[run_set_fail]='ошибка: BMC не принял скорость %s%%'
	[run_stopped]='остановлен, вентиляторы 100%%'
	[run_started]='запущен: CPU %s..%s °C, диски %s..%s °C, %s..%s%%'
	[run_sensors_back]='датчики снова читаются: CPU %s °C, диски %s °C → %s%%'
	[run_set]='CPU %s °C, диски %s °C → %s%%'
	[run_failsafe]='датчики не читаются %s раз подряд → 100%%'
	[run_fail_once]='датчики не ответили (%s из %s), скорость прежняя'
	[need_root]='нет доступа на запись к %s (нужен root)'
	[cal_start]='подбор минимальной скорости: вентиляторы будут менять обороты около двух минут'
	[warn_off]='WARN_ADJUST=0: пороги BMC не трогаю'
	[thr_hot]='горячо или BMC молчит: на минимальной скорости мерить нельзя, пороги не проверены'
	[thr_check]='проверяю пороги на минимальной скорости %s%% (около %s секунд)'
	[usage_set]='использование: rd450x-fan set <0-100>'
	[set_ok]='скорость %s%%'
	[set_fail]='BMC не принял команду'
	[usage]='использование: rd450x-fan [run|status|set <0-100>|calibrate|thresholds|version]'
	[cal_cmd_rejected]='BMC не принял команду скорости'
	[cal_no_rpm]='BMC не отдаёт обороты'
	[cal_no_fans]='в BMC не видно вращающихся вентиляторов'
	[cal_fans]='вентиляторы: %s'
	[cal_step]='  %s%%: %s об/мин'
	[cal_hot]='горячо или BMC молчит — подбор прерван, вентиляторы 100%%'
	[cal_no_effect]='на 50%% обороты почти как на 100%%: команда скорости на этой плате не действует'
	[cal_unstable]='вентиляторы не держат обороты'
	[cal_done]='минимальная скорость: %s%% (записано в %s)'
	[warn_no_rpm]='BMC не отдал обороты: пороги не проверены'
	[thr_too_close]='  %s: %s об/мин на минимуме слишком близко к аварийному порогу %s, порог не меняю'
	[thr_rejected]='  %s: BMC не принял порог %s'
	[thr_lowered]='  %s: предупредительный порог %s → %s об/мин (на минимуме %s)'
	[thr_restored]='  %s: предупредительный порог возвращён на %s'
)

# msg <ключ> [подстановки…] — строка сообщения на выбранном языке с переводом строки.
# Неизвестный ключ печатается как есть, чтобы пропуск в словаре не ронял службу.
msg() {
	local k=$1 f
	shift
	if [ "$(msg_lang)" = ru ]; then f=${MSG_RU[$k]:-$k}; else f=${MSG_EN[$k]:-$k}; fi
	# shellcheck disable=SC2059 # формат берётся из словаря
	printf "$f\n" "$@"
}
