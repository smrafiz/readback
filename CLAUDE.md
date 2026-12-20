# readback

Tier map, read by `scripts/readback-tier.sh`, and targeted tests:

| Item | Your value | Example |
|---|---|---|
| Tier map | T2: `hooks/**`, `scripts/readback-tier.sh`, `scripts/readback-toggle.sh`, `scripts/settings-merge.sh`, `install.sh`, `.github/**`, `.claude-plugin/**`; T0: `docs/**`, `tests/**`, `assets/**`, `README.md`; else T1 | |
| Targeted test | `hooks/**`: `bash tests/test-hooks.sh` (about 4 min; timeout 600000), `bash tests/test-bypass.sh`, `bash tests/test-supercharger.sh` (rc 0 skip without Supercharger) and `bash tests/test-toggle.sh`; `scripts/readback-toggle.sh`: `bash tests/test-toggle.sh`; `scripts/readback-tier.sh`: `bash tests/test-tier.sh`; `install.sh`, `scripts/settings-merge.sh`, `skills/**`: `bash tests/test-install.sh`. Run unpiped and check the exit code | |
