# PolyStrata arm harness — one-variable-at-a-time tuning on a single box

Used for the MSI-GP65 round ([../diaries/MSI-GP65.md](../diaries/MSI-GP65.md)) on
`tiel-coder-35b-a3b-ud-q4_k_xl`. Where `polystrata-bench.ps1` is a single endpoint
benchmark, this is the full loop: stop the engine, start it with one changed flag, settle,
run a fixed probe set, dump the engine-log slice for that run. Numbers come from the
engine's own `timings` object, never wall-clock guesses.

Lives on the box at `C:\Users\Garnell\playground\<room>\bench\`. Paths are hardcoded to
that machine, which is the point — this is a homelab ops repo.

## Files

| File | What it does |
| --- | --- |
| `drive.ps1` | Reads an arm list and runs each arm in order. `-List arms.txt -Base <config.json>` |
| `launch.ps1` | Starts `drive.ps1` detached so the Room/SSH session can close mid-round; `-List <file> -Tag <name>` |
| `run-arm.ps1` | One arm: kill engine, start detached with a config, wait for readiness, settle 55 s, probe, dump log |
| `concurrency.ps1` | 1-vs-2 concurrent request test against whatever the engine is already running |
| `maxctx2.ps1` | One near-`--max-context` prompt with a needle, sampling VRAM and free RAM during the read |

## Arm list format

Pipe-delimited, one arm per line, `none` for empty fields:

```
label | add-args | remove-args | env | xl(warm|cold) | quality(q)
09-pb-rx | --prompt-batch 2048 --ram-experts-mib -1 | none | none | warm |
12-all-in | --prompt-batch 2048 --ram-experts-mib -1 --kv q8_0 | none | none | cold | q
```

`drive.ps1` builds a per-arm config from `-Base` (a **pristine** base config — if you edit
the live config mid-round, point `-Base` at the untouched backup or arms inherit each
other's flags), then `run-arm.ps1` writes `arm-<label>/bench.json`, `quality.json`,
`needle.txt` and `engine-log.txt`.

## Probe set

- `L1` / `L2` — 5,452-token synthetic Go reference prompt, cold then resent. `L2` read
  speed is the prompt-cache check; `L2` decode is the interactive number.
- `S` — 215-token short prompt. Short-prompt prefill is where `--prompt-batch` shows up.
- `XL` — 61,346-token prompt with a `LANTERN <number>` needle planted at 55% depth. The
  needle must come back or the arm is wrong however fast it is.
- `-Quality` — six greedy prompts (fact, arithmetic, Go, Python→Rust, prose, a
  2,536-token summary) at `max_tokens 300`, answers saved verbatim for diffing between
  arms.

Settle **55 s after readiness** before probing: the engine rebuilds its expert cache, and
a probe run too early reads as a slow config.

## Reading a run

Each arm ends with `freeRAM_GB=` and a `nvidia-smi` line; the per-arm `engine-log.txt` is
what shows *why* a number moved — expert cache size in VRAM, KV row size, parked-
conversation sizing, expert swaps. Read it before believing any speed difference.

## Gotchas that cost time

- PowerShell 5.1: write JSON with `[System.IO.File]::WriteAllText`, not `Set-Content
  -Encoding UTF8` (BOM breaks the engine's config read). Never pass inline JSON on the
  command line.
- `--window 12` and anything over 8 makes `strata-poly` print "a window is 1 to 8 tokens"
  and exit; the arm just reports `ENGINE-NOT-READY`. Check the engine log, do not retry.
- `--mtp` and `--spec` are **not** options of `strata-poly` (`unknown option`); that build
  takes its draft block from the model file and runs it by default.
- Keep `-Base` pointing at a pristine config, and re-check each generated arm's `args:`
  echo for duplicated flags.

## Second round, on MSI2 (`strata.exe`) — what the harness needed on top

MSI2 (192.168.1.3, see [../diaries/MSI-Vector.md](../diaries/MSI-Vector.md)) needed a
rewritten runner, at `C:\Users\Garnell\playground\msi2-arm\` on that box:
`run-arm-v3.ps1` + `make-arm.ps1` (engine args) + `make-arm-env.ps1` (engine env vars via
the config's `"env"` block, which `server.py` passes to `strata.exe`). Two additions were
load-bearing:

- **A live-args guard.** After the engine starts, read its `Win32_Process` command line,
  assert every arm-specific flag is present and `--max-context` is unchanged, and abort the
  arm if not. Without it the first batch produced four identical columns, because the serve
  layer regenerates `"args"` from its own model record and silently drops hand edits — the
  override has to go in `"user_args"`.
- **Stop the serve layer by `server\.py`, not by config filename.** Arm configs carry
  different names, so a filter written against one name lets a stale serve layer survive and
  keep respawning the engine with base args.

Also probe the LAN address, not loopback: MSI2's server binds `192.168.1.3:8080` only.
Before tuning a box like this one, measure the drive and read the engine's own prefill plan
(`file set ... does not fit the page cache ... -> about N GB read from the drive per 32768-
token prompt`). If the arithmetic already puts you near the drive's ceiling, no flag on the
list will move cold long prompts and the arms are better spent elsewhere.
