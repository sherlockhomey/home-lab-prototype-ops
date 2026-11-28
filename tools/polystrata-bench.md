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

## Next

1. **MSI-GP65 (192.168.1.4)** — this is the machine Linger runs on, so no WinRM is
   needed and a restart is a local action. Biggest headroom: the launch config
   `terminal\strata-tiel-ud-q4_k_xl.json` loads an MTP draft model but passes no
   `--draft` / `--spec` flags, so speculative decoding never runs. Compare against
   MSI2's flag set, which already has draft + int8 KV + mmap-experts + spec decode.
2. **MSI2 (192.168.1.3)** — already tuned; tune the existing draft/spec parameters.
3. Settle slots per machine after each round (plan: ENG-LLM3 2, the rest 1), because
   expert spill makes a second concurrent request cost far more than compute-split alone.

Backups of every launch config touched: `.bak` on MSI, `.bak2` on X11SSV-Q.
