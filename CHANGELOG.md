# Changelog

[Русский](CHANGELOG.ru.md) · **English**

## Unreleased

### Changed

- The architecture document is now in English: `docs/architecture.md`, with the Russian version in `docs/architecture.ru.md` (previously `docs/устройство.md`).
- `CHANGELOG.md` and `CONTRIBUTING.md` are now in English, with the Russian versions next to them (`*.ru.md`).

## v0.3.1 — 2026-12-06

### Added

- A link to the project's Ko-fi page at the end of the installation. Nothing is added to the service or the log.

## v0.3.0 — 2026-12-06

### Added

- Program messages, the service log and the installer in English. The language follows the locale; the installer writes the language of its session to the settings (`MSG_LANG=en` or `ru`), and it can be changed there or with the `RD450X_FAN_LANG` variable.

### Changed

- Comments in the settings file in both languages, the systemd service description in English.

## v0.2.2 — 2026-12-06

### Added

- After calibration the service lowers the BMC fan warning threshold to 80% of the RPM at the minimum speed. Before, at 15% a fan spun exactly at the factory threshold of 820 RPM, and the BMC log filled up with "below threshold / back to normal" alarms. The critical threshold is not touched. The old thresholds are saved to `WARN_ORIG` and restored on uninstall; to turn this off, set `WARN_ADJUST=0`.
- The `rd450x-fan thresholds` command: the same check without a new calibration. After an update the installer runs it once.

## v0.2.1 — 2026-12-05

### Changed

- A single failed sensor reading no longer switches to 100%: the reading is retried, and 100% comes only after three failed readings in a row (`FAIL_LIMIT`, `RETRY_DELAY`).
- When the sensors answer again, the normal speed returns at once, without the three-minute wait.

## v0.2.0 — 2026-12-05

### Added

- Finding the minimum speed for the server's fans: `rd450x-fan calibrate`. It also checks that the speed command works on this board.
- The installer runs the tests on the user's machine and calibrates the speed on the first install; if the tests fail it installs nothing, and if calibration fails it does not enable the service.

### Changed

- The main README is now in English (`README.md`), the Russian one is `README.ru.md`.

## v0.1.0 — 2026-12-05

### Added

- The `rd450x-fan` service: Lenovo RD450X case fan speed by CPU temperature (BMC) and the hottest disk (SMART).
- Lowering the speed after a `HOLD` delay, repeating the command after a BMC reset, 100% on sensor errors and on stop.
- The `status`, `set`, `version` commands.
- One-command installer: packages, board and BMC check, update without losing settings, `--uninstall`, `--purge`.
- Configurable speed command (`FAN_RAW`) and CPU sensors (`CPU_SENSORS`) for other boards.
- Tests without hardware (`tests/run.sh`).
