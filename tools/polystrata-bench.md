# PolyStrata benchmark helper

Runs against any PolyStrata `--serve` endpoint on the LAN. Reads timings from the
`timings` object the server returns, so the numbers are the engine's own, not wall-clock
guesses. No credentials in this file; run it on the box itself or point `$base` at it.

Note: these servers expose `/v1/chat/completions` only. `/v1/completions` returns 404.

```
powershell -ExecutionPolicy Bypass -File tools\polystrata-bench.ps1 -Basehttp://192.168.1.5:8080
```

What to read in the output:

- `readTok_s` on REP1 is prompt-processing speed on a prompt the cache has never seen.
  This is the number that separates a fast card from a slow one.
- `decodeTok_s` on REP1 is cold decode (weights still being paged in). Ignore it as a
  target; it always improves.
- `readTok_s` on REP2 should be thousands: the prompt cache hit. If it is not, the cache
  is not engaging.
- `decodeTok_s` on REP2 is the number that matters for interactive use, since real
  sessions repeat on a warm context.

Method that worked on X11SSV-Q, one variable at a time: pick a fixed config, restart the
engine, run this script, change one machine-level `STRATA_*` environment variable,
restart, run again. Compare REP1/REP2 pairs. The engine resets its expert cache on every
restart, so let it sit ~50 s after start before measuring.

## Done

X11SSV-Q (192.168.1.5): see [../diaries/X11SSV-Q.md](../diaries/X11SSV-Q.md). Config kept
at context 32768, `--kv q8_0`, `--ram-experts-mib -1`; warm decode 14-20 tok/s. Rejected
there: `STRATA_SM75_PERF=1` (prompt 15.1 vs 22.5 tok/s) and a wider CPU prompt share.

MSI-GP65 (192.168.1.4): see [../diaries/MSI-GP65.md](../diaries/MSI-GP65.md). Kept
`--prompt-batch 2048 --ram-experts-mib -1` with context **131072 unchanged**; prompt read
558 → 765 tok/s, warm decode 48.9 → 64.3 tok/s. Rejected: `--kv q8_0` — on this
architecture the 132k attention cache is only ~142 MiB in fp16, so quantising it frees
nothing and cost 13% on long prompts — plus `--ram-experts-mib 12288` (decode halved),
`--threads 12`, `--kv-resident 32768`, `--vram-pool`, `--window 1`, `STRATA_BF16_TC=1`.
The assumption that this box ran without speculative decoding was wrong: `strata-poly`
takes its MTP draft block from the model file and runs it at `--window 8` by default, and
refuses any wider window. The arm harness used for the round is documented in
[polystrata-arm-harness.md](polystrata-arm-harness.md).

MSI2 (192.168.1.3): see [../diaries/MSI-Vector.md](../diaries/MSI-Vector.md). Kept
**`--kv k8v4`** applied through `"user_args"` (not `"args"` — the serve layer rebuilds
`args` from its own model record and discards hand edits), context **131072 unchanged**.
Expert cache 2294 → 2559 slots and drive passes per 32k prompt 7 → 6 (247 → 211 GB), worth
~8-13% on a cold 128k prompt and warm decode 30.8 → ~48 tok/s. Rejected: `--kv-grow`,
manual `--expert-cache 3072/4096`, `--draft-conf 0.6`, `STRATA_PF_SMALL=0`,
`--host-core last`, `--conversation-cache-mib 0` / `--prompt-cache 1`,
`--expert-cache-per-layer`, and three prefill-path env arms that left the prefill plan
byte-identical. Reason most arms were flat: **the box is drive-bound at ~93% of its NVMe's
sequential ceiling** (measured 1.74 GiB/s sequential, 0.60 GiB/s scattered at expert-blob
size) because the 32.9 GiB expert set does not fit the 17.8 GiB page cache. Quality A/B
matched on all six prompts and the 128k needle was correct in 19/19 arms. Speculation was
already at maximum (`--draft dflash2 --spec 6 --draft-conf 0.8`); the brief's assumption
that the config pinned `--spec 4` was wrong — that value is in the JSON but never reaches
the engine.

## Next

1. Slots. MSI-GP65 measured: `terminal\serve\server.py` serialises requests on a FIFO, so
   there is no engine slot to set on that box, and a queued second request loses latency
   (23.4 s against 13.1 s) but not throughput. ENG-LLM3 still to be measured at 2.

Backups of every launch config touched: `.bak` and `.bak-20261128` on MSI, `.bak2` on
X11SSV-Q, `.bak-k8v4` on MSI2.

Two method rules this round added, both learned the expensive way:

- **Read the live engine command line before trusting any arm.** The serve layer's
  `engine_args()` regenerates `"args"` from its own model record at every start, so a
  hand-edit to the config is silently dropped and every "arm" runs the same base flags.
  Durable overrides go in `"user_args"`. Assert each arm's flags are present on
  `Win32_Process` for `strata.exe` (and that `--max-context` did not move) before probing.
- **Match the serve layer by `server\.py` in its command line, not by config filename.** A
  filter written against one config name lets another serve layer survive the stop and
  keep respawning the engine with the wrong args.

Also: these servers may bind the LAN address rather than loopback — MSI2 listens on
`192.168.1.3:8080` only, so a `127.0.0.1` probe reads as a dead engine.
