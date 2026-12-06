# How it works

[Русский](architecture.ru.md) · **English**

rd450x-fan is a bash service. The logic is split into small files so it can be tested without the hardware.

## Files

| File | What it does | Installed to |
|---|---|---|
| `bin/rd450x-fan` | the service loop and the `status`, `set`, `calibrate`, `thresholds`, `version` commands | `/usr/local/sbin/rd450x-fan` |
| `lib/i18n.sh` | messages in English and Russian, language choice | `/usr/local/lib/rd450x-fan/` |
| `lib/control.sh` | the curve and the decision whether to send a command; pure functions | `/usr/local/lib/rd450x-fan/` |
| `lib/sensors.sh` | CPU temperature (IPMI) and disk temperature (SMART) | `/usr/local/lib/rd450x-fan/` |
| `lib/bmc.sh` | the fan speed command | `/usr/local/lib/rd450x-fan/` |
| `lib/fans.sh` | fan RPM from the BMC | `/usr/local/lib/rd450x-fan/` |
| `lib/calibrate.sh` | finding the minimum speed | `/usr/local/lib/rd450x-fan/` |
| `lib/thresholds.sh` | the BMC fan warning threshold, fitted to the minimum speed | `/usr/local/lib/rd450x-fan/` |
| `etc/rd450x-fan.default` | default settings | `/etc/default/rd450x-fan` |
| `systemd/rd450x-fan.service` | systemd unit | `/etc/systemd/system/` |
| `install.sh` | install, update, uninstall | — |
| `tests/run.sh` | tests with the mocks in `tests/mocks/` | — |
| `scripts/build.sh`, `scripts/release.sh` | archive and release | — |

## Loop

Every `INTERVAL` seconds:

1. Read the hotter CPU temperature (`ipmitool sensor reading "CPU1 Temp" "CPU2 Temp"`). If the BMC did not answer or the sensor gave no number, the reading is retried after `RETRY_DELAY`. If the retry fails too, the reading counts as failed and the speed stays as it is. After `FAIL_LIMIT` failed readings in a row the speed goes to 100%. When the sensors answer again, the required speed is set at once, without `HOLD`: it was a read failure, not heating.
2. Read the hottest disk (`smartctl -n standby -A`). Sleeping disks are skipped so they are not woken up.
3. Compute the required speed from the two curves and take the higher one.
4. `decide` chooses what to do: raise at once; lower only if the lower speed has been enough for `HOLD` seconds in a row and the difference is at least `STEP`; every `RESEND` seconds repeat the current speed.

On `SIGTERM` or `SIGINT` the service sets 100% and exits. `ExecStopPost` in the unit sets 100% once more, in case the process crashed.

## Speed command

`ipmitool raw 0x2e 0x30 00 00 <byte>`: the percentage as one byte in hex (`0x32` = 50%). If the command is not repeated, the BMC keeps the speed until a reset or a power loss, then goes back to 100%. What the `00 00` bytes mean is not documented anywhere; on the RD450X the command applies to all system fans at once. The BMC does not see 3-pin CPU fans, and the command apparently does not affect them.

## Calibration

`calibrate` first sets 100% and remembers the fans that report RPM. Then it steps down through `CAL_STEPS`; at each step it waits `CAL_SETTLE` seconds and takes the lowest RPM of two readings. The steps stop at the first one where any fan drops below `CAL_MIN_RPM` (400). The minimum is the last good step plus `CAL_MARGIN` (5%). At the 50% step it checks that the RPM dropped to at least `CAL_WORKS` (85%) of full speed; otherwise the command is considered to have no effect (exit code 3). Before every step the temperatures are checked: at the high threshold it sets 100% and exits with code 4. The service is stopped during calibration and started again after a successful run.

After calibration, at the speed it found, `warn_fit` measures each fan's RPM again (the lowest of two readings) and compares it with the BMC warning threshold (`ipmitool sensor get`). If the threshold is above `WARN_RATIO` % (80) of the RPM, it is lowered to that value (`ipmitool sensor thresh <sensor> lnc <rpm>`), the old one is saved to `WARN_ORIG` and the check date to `WARN_CHECKED`. If the new threshold would not be above the critical one, the threshold is left alone: it means the minimum speed is too low. `rd450x-fan thresholds` does the same without calibration: it stops the service, sets `MIN_PCT`, measures, adjusts and starts the service. Uninstalling restores the thresholds from `WARN_ORIG`.

## Installation

1. Check the board (`/sys/class/dmi/id/board_name`), install packages.
2. Run `tests/run.sh` on this machine; if they fail, nothing is installed.
3. Copy the files; existing settings are not touched, new values go to `.new`.
4. `rd450x-fan status` checks the connection to the BMC; without it the service is not enabled.
5. Calibration runs on the first install or if the settings have no `CALIBRATED`. If there was no calibration and the settings have no `WARN_CHECKED`, `rd450x-fan thresholds` runs once. Exit code 2 or 3 disables the service and leaves the fans at 100%. Exit code 4 is a warning, and `MIN_PCT` from the settings stays.
6. Enable the service.

On the RD450X, below about 25% the board itself holds the fans at around 820–900 RPM: they do not stop, and calibration reaches the last step (10% → minimum 15%).

## Why these default thresholds

They were tuned on a host with two Xeon E5-2698 v4 under tower coolers in an ATX case. The CPUs hardly depend on the case fans (49–52 °C at both 20% and 100%). The limit is the disks: the hottest one (ST8000AS0002, operating limit 60 °C) stays at 54–55 °C at both 20% and 40%. That is why the disk curve starts at 56 °C: otherwise the fans swing between 20 and 40% for nothing. Lowering the speed with the `HOLD` delay removes such swings when the temperature sits right at a threshold.

## Tests

```bash
tests/run.sh
```

`tests/mocks/ipmitool` and `tests/mocks/smartctl` replace the real programs through `PATH`. The tests cover the curve, `decide`, parsing of sensors and RPM, the command bytes, the service behaviour (the first command, 100% on stop and on sensor failure), calibration on a mock board (normal, slow and early-stalling fans, a board that ignores the command, overheating, no fans) and the installer into a separate directory (`RD450X_FAN_ROOT`): from a clone, from an archive, refusal on another board and on failed tests.

The `ipmitool` mock keeps the last speed in `MOCK_STATE` and reports RPM based on it. The installer runs the tests itself, so a nested run (`RD450X_FAN_TESTING=1`) skips the section that calls the installer with tests again.
