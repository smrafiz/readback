# Contributing

- One rule change per pull request.
- Label every claim in the change as MEASURED (computed from data you can name), INFERRED (your reasoning) or PUBLISHED (a paper or document you link). Unlabelled numbers are removed.
- Say what the data does not show. Do not claim effectiveness beyond the evidence.
- Keep rules stack-agnostic. Stack-specific content belongs in a project's own `PROJECT.md`.
- `rules/readback.md` stays under 2.2 KB; each `SKILL.md` stays under 60 lines.
- Run `tests/test-install.sh` after changing `install.sh` or anything under `skills/`. It uses a temp HOME and needs no network.
- `skills/readback-tier/PROJECT.md` must match `templates/PROJECT.md`; the install test checks it.
- Sign-off (`git commit -s`, Developer Certificate of Origin) is welcome but optional.
