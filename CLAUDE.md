# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A heartbeat (dead man's switch) monitor built from three Runbook Automation jobs plus PagerDuty, with a bash CLI and an installer. The docs are customer-facing and positioned as PagerDuty Heartbeat Monitoring: a PagerDuty capability built on Runbook Automation, part of the PagerDuty reliability platform, with Opsgenie heartbeat migration as the main use case. `docs/images/banner.png` carries the PagerDuty logo and swirl; diagrams use PagerDuty green `#048A24`. Do not claim product support, SLAs or roadmap that nobody has confirmed. Plain language, no internal instance names, tokens or account details in anything committed. Write them the way a person on the team would explain it to a customer: ordinary paragraphs, contractions, "we" and "you", an honest aside where something caught us out. Avoid bold lead-ins on every bullet, FAQ-style bolded questions, and tables for things that read fine as a sentence. Tables stay for genuine lookups (troubleshooting, settings, test results).

## Commands

```bash
make test                      # offline: CLI against tests/mock_server.py, installer rendering
make lint                      # shellcheck + YAML parse (needs shellcheck and ruby)
make render NAMES="a b"        # generated job files into build/, no API access needed
scripts/install.sh a b         # live install; needs RD_URL, RD_TOKEN, RD_PROJECT
```

There is no single-test runner. Each case is one `t ...` line in `tests/run.sh`; comment out the others or copy the line.

## How the pieces fit

- `jobs/heartbeat-ping-jobs.yaml` and `jobs/heartbeat-sweep.yaml` are working examples for three names **and** the templates the installer renders from. `scripts/install.sh` takes the first ping job and the first sweep step and substitutes the literal `prod-eu-prometheus`. Keep that name in the first entry of both files, and keep the sweep's `commands:` / `keepgoing:` lines at their current indentation, or rendering breaks. `make test` catches this.
- A heartbeat argument can carry its own window, `name=26h`; the installer appends `-recent_filter 26h` to that sweep step's `args:` and rejects `m` (months). Each run regenerates the sweep's steps, so hand edits to them are lost.
- `examples/terraform/` mirrors the installer with the `rundeck/rundeck` provider. It imports `jobs/heartbeat-check.yaml` with curl and makes the same four substitutions, because the provider has no conditional steps. A change to those literals or to job names and groups has to be made in both places.
- `jobs/heartbeat-check.yaml` is the logic. The installer rewrites four literals in it with sed: the `CHANGE-ME` base URL, `keys/project/heartbeat/`, and the two PagerDuty URL defaults. Changing those strings means changing the installer.
- The check finds ping history by job name (`heartbeat-ping-<name>`) through the executions API; PagerDuty holds the alert state under dedup key `heartbeat-<name>`. Nothing else stores state.
- `bin/heartbeat` parses JSON with sed/grep after stripping whitespace, deliberately, to stay bash-and-curl only. Do not add jq or python to it.

## Rules learned from the live test (see docs/verification.md)

These all imported or ran wrongly at first on Runbook Automation 6.3.0. Do not regress them.

- Conditional steps and their HTTP sub-steps are both `nodeStep: false`. Mixed kinds fail import.
- Secure options used in step configuration need `valueExposed: true`; with `false` they expand to nothing.
- `json-mapper` names captured values from the keys in the filter object and ignores `prefix`. Use distinct keys (`recent_total`, `open_total`), never the same key in two steps.
- An unresolved `${data.x}` stays as literal text, so `!= '0'` is true. A condition that reads a missing variable will fire.
- No `log-data-step`: at DEBUG it prints secure option values.
- `recentFilter` minutes are `n`; `m` is months.
- Webhook authorization strings are matched against the whole `Authorization` header, and can only be enabled by updating an existing webhook (create ignores `useAuth`).
- In Alertmanager, `repeat_interval` must be shorter than `group_interval`. Equal values (1m/1m) measured one ping every two minutes; 30s/1m gives one a minute.
- Checks run inside the sweep's execution as job references, so volume is one sweep plus one ping per heartbeat per minute.
- A second ping within about a second gets HTTP 400 `Limit of running executions`; the CLI treats that as success.

## Live testing

Use a scratch project and a throwaway low-urgency PagerDuty service. Importing the sweep with its schedule on makes every heartbeat alert within a minute unless pings are flowing; the installer disables it after import for that reason.
