# CLEVO (192.168.1.5) — PolyStrata tuning log, 2026-11-27

Box: Supermicro X11SSV-Q desktop (the old CLEVO P65 laptop died; only its drive moved
here — the earlier "laptop" framing in `Clevo-P65.md` is stale). i7-6700K, 2 x 8 GB
DDR4-2667 in 2 slots (board ceiling 32 GB), T1000 8 GB (Turing, sm_75), no battery.
Drives: iDsonix 954 GB on D:, Samsung 850 EVO M.2 250 GB on C:. **Both report bus
`IDE`** — the M.2 socket on this board is SATA-only, so an NVMe drive will not drop
into it without a PCIe adapter.

Model served: `Inkling-2-Mini-UD-Q3_K_XL.gguf` (12.7 GB) from `D:\repos\PolyStrata-data`.

## Config in effect after this round

`D:\repos\PolyStrata\terminal\strata-inkling-ud-q3_k_xl.json` (previous kept as `.bak2`):

```
--model D:\repos\PolyStrata-data\models\inkling-UD-Q3_K_XL\Inkling-2-Mini-UD-Q3_K_XL.gguf
--max-context 32768
--expert-profile D:\repos\PolyStrata-data\packs\inkling-ud-q3_k_xl\expert-profile.txt
--attn-requant q5_k
--loop-bf16
--kv q8_0
--ram-experts-mib -1
```

Machine environment: `STRATA_POLY_MIRROR=1` (kept, though the engine declines it — see
below), `STRATA_SM75_PERF=0`. Started detached by scheduled task `PolyStrataCLEVO`.

Engine line worth knowing: it loads 1171-1178 of 3072 routed experts in VRAM (4.5 GiB)
and wants a 7.2 GiB pinned copy of the rest, but only ~6.5 GiB of RAM is free once it is
loaded, so it logs "prompts are staged from the mapped files" instead. **16 GB of RAM is
the hard reason the pinned tier never engages on this box.** With the cache settling it
trims itself to ~1325 experts (5.03 GiB, ~535 MiB VRAM free).

## Measured

Prompt sizes are synthetic Go snippets; "cold" = a prompt the cache has not seen,
"warm" = the same prompt resent (prompt cache hit).

| Arm | prompt tok | read tok/s | decode tok/s |
| --- | --- | --- | --- |
| earlier default config (ctx 65536, no `--kv`, default RAM experts) | 1801 / 3549 / 5309 | 21-24 | 11.1 / 12.7 |
| `--kv q8_0`, ctx 32768, `--ram-experts-mib -1` | 3549 / 5309 | 23.8 / 24.0 | **19.6 / 19.8** |
| same, ctx 16384 | 7945 | 24.7 | 11.2 cold, 14.4 warm |
| `STRATA_SM75_PERF=1` | 1531 | 15.1 | 10.7 cold, 17.3 warm |
| `STRATA_SM75_PERF=0` (same prompt, A/B) | 1531 | 22.5 | 10.4 cold, 16.8 warm |
| `STRATA_PREFILL_CPU_SHARE_AUTO=1 --MAX 4096` | 1531 | 20.7 | 10.8 cold, 14.4 warm |

Decode in a warm session is **14-20 tok/s**, inside the 10-15 target and comfortably
above it on some runs. That is the goal met.

Switches tested and rejected: `STRATA_SM75_PERF=1` was *slower* at prompt reading on this
card (15.1 vs 22.5 tok/s) with no decode gain, so it is off. Widening the CPU prompt
share changed nothing measurable, so it is unset again. Context stays at 32768.

## The real bottleneck: prompt processing on the T1000

A 5 s sampler during a 322-second, 7,945-token prompt read showed the disk moving about
**0 MB/s** with page reads at zero, the GPU pinned at **100%**, and the CPU 86% idle. So
the slow prompt read is the T1000's own compute, not storage or memory. Confirmed by
scale: a cached (warm) prompt of the same size reads at 2,400-31,000 tok/s.

Independent disk numbers, for the record: sequential copy to D: 215 MB/s; random 4 KB
reads 3.6 MB/s on D: and 7.9 MB/s on C:. Slow, and worth fixing eventually, but not what
is limiting inference here.

**Practical shape for this box:** it is a good short-context helper coder and a bad
long-context one. A first big prompt costs 1-5 minutes; every later turn on the same
context is instant. Keep sessions and retrieved context small, and route long-context
work to MSI2 (RTX 5070 Ti, Blackwell tensor cores).

## Crash note

`Kernel-Power` 41 with **no bugcheck code**, no WHEA and no thermal trip, at 11-27 18:43
during testing — but the same event also exists at 11-24 13:16, 11-24 13:14 and
10-27 18:43, before any of this work. On a desktop board with no battery that points at
the PSU or the board rather than the model config. Treat as unresolved hardware; do not
blame the engine settings for it. Thermal zone readout is unusable (27.8 C / 29.8 C at
idle, likely a bogus SMBus value), so thermals cannot be confirmed from WMI.

## Hardware path, in priority order

1. **2 x 16 GB DDR4-2667** (board max 32 GB, both slots currently used by 8 GB sticks).
   This is the one change that unlocks the pinned-expert tier: 7.2 GiB pinned copy needs
   RAM the box does not have at 16 GB.
2. PCIe-to-NVMe adapter or a board with an M-key slot, if the disk ever matters — it
   does not for inference today.
3. PSU, if the 41s keep recurring.
