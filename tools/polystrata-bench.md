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

## Next

1. **MSI2 (192.168.1.3)** — already tuned; tune the existing draft/spec parameters. Its
   launch config keeps `--max-context 131072` and that is a firm requirement too, same as
   MSI-GP65: verify the window end to end rather than trusting the config line. Note it
   runs a different engine binary (`strata.exe`) and architecture, so its `--spec` and
   int8-KV vocabulary does not exist in `strata-poly` and vice versa — re-derive the flag
   list from each binary's own `--help`. That config already pins int8 KV and `--spec 4`;
   measure what each costs rather than assuming either is free.
2. Slots. MSI-GP65 measured: `terminal\serve\server.py` serialises requests on a FIFO, so
   there is no engine slot to set on that box, and a queued second request loses latency
   (23.4 s against 13.1 s) but not throughput. ENG-LLM3 still to be measured at 2.

Backups of every launch config touched: `.bak` and `.bak-20261128` on MSI, `.bak2` on
X11SSV-Q.
