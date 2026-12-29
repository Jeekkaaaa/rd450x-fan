# rd450x-fan

Quiet fans for the Lenovo RD450X server board.

With CPUs that are not on its built-in list, the RD450X runs the chassis fans at 100% even when the hardware is cold. rd450x-fan is a small systemd service on the host. It reads CPU temperatures (from the BMC) and disk temperatures (via SMART) and sets the fan speed itself: quiet while things are cool, faster when they heat up.

Messages and the log are in English or Russian: the installer uses the language of your session and saves it as `MSG_LANG` in the settings. [Русская версия](README.ru.md)

## Install

On a host with an RD450X board (Proxmox VE, Debian, Ubuntu, Fedora/RHEL family, Arch), as root:

```bash
curl -fsSL https://github.com/Jeekkaaaa/rd450x-fan/releases/latest/download/install.sh | bash
```

The installer adds `ipmitool` and `smartmontools`, checks that the board is an RD450X, runs the test suite on your machine, checks that the BMC responds, finds the lowest fan speed your fans can hold (about two minutes, it gets loud), and only then enables the service. Running it again updates the program and keeps your settings and calibration.

Install it on the host itself, not in a container or VM: the service needs local IPMI (`/dev/ipmi0`).

## Usage

```bash
rd450x-fan status              # temperatures and the speed the controller picks
journalctl -u rd450x-fan -f    # log: only speed changes are written
rd450x-fan set 50              # set a speed once by hand (the service will override it)
rd450x-fan calibrate           # find the minimum speed for your fans again
systemctl stop rd450x-fan      # stop: fans go back to 100%
```

Settings live in `/etc/default/rd450x-fan`; run `systemctl restart rd450x-fan` after editing.

| Setting | Default | Meaning |
|---|---|---|
| `CPU_LOW`, `CPU_HIGH` | 60, 80 °C | curve for the hottest CPU |
| `HDD_LOW`, `HDD_HIGH` | 56, 60 °C | curve for the hottest disk |
| `MIN_PCT`, `MAX_PCT` | 20, 100 % | speed limits (`MIN_PCT` is set by calibration) |
| `HOLD` | 180 s | lower the speed only after this long without heating |
| `STEP` | 5 % | smaller decreases are not sent |
| `RESEND` | 300 s | repeat the command (after a reset the BMC goes back to 100%) |
| `INTERVAL` | 15 s | how often to measure |
| `FAIL_LIMIT` | 3 | go to 100% only after this many failed readings in a row |
| `RETRY_DELAY` | 1 s | a failed reading is retried once after this pause |
| `WARN_ADJUST` | 1 | lower the BMC fan warning threshold under the minimum speed (0 — leave BMC thresholds alone) |
| `WARN_RATIO` | 80 % | the new warning threshold as a share of the RPM at the minimum speed |
| `MSG_LANG` | from the locale | `en` or `ru`: language of messages and the log (the installer writes it) |

Below the low threshold the speed is `MIN_PCT`, above the high one `MAX_PCT`, linear in between. The higher of the CPU and disk curves wins.

## Calibration

`rd450x-fan calibrate` steps the fans through 100, 70, 50, 40, 30, 25, 20, 15 and 10%, waits for the speed to settle and reads the RPM from the BMC. The minimum is the lowest step where every spinning fan still does at least 400 RPM, plus 5%. It is written to `MIN_PCT` in the settings, with the measurements in `CALIBRATED`. If the fans barely slow down at 50%, the speed command does not work on this board and the service is not enabled. If a CPU or disk reaches its upper threshold during calibration, the fans go to 100% and calibration stops.

## BMC warning threshold

At the minimum speed the fans can sit exactly on the BMC's factory warning threshold (on the RD450X: 820 RPM at 15%). The BMC raises an alarm when the reading is not above the threshold, and the sensor reads in 82 RPM steps, so the BMC event log fills up with "below threshold / back to normal" pairs. After calibration the service lowers the Lower Non-Critical threshold of each such fan to `WARN_RATIO` % of its RPM at the minimum speed. The Lower Critical threshold is not touched, so the BMC still notices a stopped fan. The previous values are stored in `WARN_ORIG` and restored on uninstall. Without a new calibration: `rd450x-fan thresholds`. After an update the installer runs this check once.

## Safety

If the sensors cannot be read three times in a row (about 45 seconds), the service crashes or is stopped, the fans go to 100%. A single failed reading (the BMC is sometimes busy) is retried and does not change the speed; once the sensors respond again, the normal speed returns right away. Sleeping disks are not woken up. The installer will not enable the service if the BMC does not respond, and refuses boards other than the RD450X (override with `RD450X_FAN_FORCE=1` only if you know what you are doing).

## Uninstall

```bash
curl -fsSL https://github.com/Jeekkaaaa/rd450x-fan/releases/latest/download/install.sh | bash -s -- --uninstall
```

`--uninstall` keeps the settings, `--purge` removes them too. After removal the BMC controls the fans again.

## Other boards

The speed command `ipmitool raw 0x2e 0x30 00 00 <percent>` is a Lenovo OEM command, tested only on the RD450X. Temperature reading is generic. For another board with the same command layout you can set your own prefix (`FAN_RAW`) and CPU sensors (`CPU_SENSORS`) in the settings, but only if you know exactly what the command does on your board.

## Development

How it works and how to run the tests: [docs/architecture.md](docs/architecture.md); development rules: [CONTRIBUTING.md](CONTRIBUTING.md). Tests: `tests/run.sh`, no hardware needed.

## Support

[![Support me on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/jeekkaaaa)

## License

In short: install the software with the official installer and control the fans of your own servers free of charge for personal purposes. The code is open so that you can see how it works. Use in a company, paid services and sale, as well as using the code in your own project, modifying it or publishing it elsewhere, need permission: [write to the author](https://github.com/Jeekkaaaa/rd450x-fan/issues). Full text: [LICENSE](LICENSE).
