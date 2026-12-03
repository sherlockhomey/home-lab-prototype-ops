# Supermicro X11SSV-Q (CLEVO, 192.168.1.5) — PolyStrata tuning log, 2026-11-27

Box: Supermicro X11SSV-Q desktop. The old CLEVO P65 laptop died and only its drive moved
here, hence the hostname. i7-6700K, 2 x 8 GB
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

# Strata engine port (Inkling-2-Mini-SQ-10), 2026-12-03

The same box, the new engine: Strata (`D:\repos\Strata`) serving
`Inkling-2-Mini-SQ-10.strata` through `serve/server.py` on 192.168.1.5:8080. The run
config `D:\repos\Strata\terminal\strata-inkling-2-mini-sq-10 .json` (space in the name —
that is what setup wrote) carried the PolyStrata expert split as engine args:
`--vram-experts-gb 1.77 --ram-experts-gb 5.84 --ssd-experts`. That transplant is the
whole story of this round.

## Root cause, isolated with the engine's own `--bench`

`strata-inkling.exe --bench --prompt-len 1024 --gen 64`, one run ~70 s, direct — the
serve layer adds nothing except its own config file (proven, see the arm-20 note):

| Arm | experts placement | prefill tok/s | decode tok/s |
| --- | --- | --- | --- |
| ported PolyStrata split (`1.77 / 5.84 / --ssd-experts`) | 615 VRAM / 2457 SSD | 16.3 | **0.4-0.6** |
| **auto (flags removed)** | **1167 VRAM (3.27 GiB) / 1905 host** | **34.5** | **6.9** |
| auto + `--vram-experts-gb 4.5` | capped at 1167 anyway | 34.3 | 6.9 |
| auto + DSpark drafter | DSpark took 76 MiB | 34.3 | 5.7 (net loss) |
| `--cpu-threads 16` | auto | 34.6 | 6.9 (no gain; 8 logical cores) |
| `STRATA_INK_EXACT=0` (force GPU copy-lane) | auto | 34.2 | 6.8 (worse) |
| `STRATA_INK_DRAFTER=dflash2` | REFUSED: experts need 8.0 GiB, 2.6 fit with the drafter | — | falls back to auto |

The split lands 2457 experts on SSD with a 59-slot pinned DMA ring; the launch probe
measures both cold lanes at **2.2-2.5 s/token** and decode crawls at 0.4-0.6. Auto keeps
1167 experts on the card and a 5.09 GB host arena (pageable + pinned bounce ring — the
arena exceeds the 35%-of-available-RAM pin rule at 11 GB free); the probe picks the CPU
lane at 76 ms/token and decode lands at 6.9. InkTier explicitly refuses a RAM copy of
the card's experts (3.27 GiB more vs 10.34 available, 4.74 already planned) — the
`--ram-experts-mib -1` parity PolyStrata enjoys here is not reachable on this engine at
16 GB. Winner: **plain auto, no flags, no env**.

**Arm-20 caution:** a serve arm that "ran the winner config" and still showed 0.4-0.5
was a harness bug — the config file had never been pushed to the box and the launcher
fell back to the space-named base file. The live engine's command line (`Get-CimInstance
Win32_Process`) is the only proof of what args are actually in effect; the config file on
disk proves nothing by itself.

## Serve-tier result (arm 21, winner config)

`D:\repos\Strata\terminal\strata-inkling-2-mini-sq-10.json` (no space — the name
`run-inkling-2-mini-sq-10.bat` already targets): base config minus the three expert
flags, ctx 131072, vision kept, drafting auto (engine chose `--draft off` for this card).
Probes are the same Go-snippet material as the 11-27 round.

| Probe | prompt tok | read tok/s | decode tok/s |
| --- | --- | --- | --- |
| L cold / warm | 5667 | 29.8 / cached (1.0 s) | 6.4 / 6.4 |
| short | 41 | — | 7.6 |
| XL cold / warm | 8844 | 28.8 / cached (1.2 s) | 6.2 / 6.2 |

Needle at 8.8k context returned correct (`4711`). Engine log: `experts=1167 VRAM / 1905
host`, Auto Host KV Offload keeps all 131072 KV tokens mapped in host RAM (2.1 GiB) —
free RAM at rest 2.6 GB, GPU 6709/8192 MiB. The serve tier matches the direct bench
(6.2-7.6 vs 6.9 decode; ~29 vs 34.5 prefill, the difference being serve's host-KV
offload and 131k context vs the bench's 32k).

## Against PolyStrata, same box

| | PolyStrata (UD-Q3_K_XL, ctx 32k) | Strata (SQ-10, ctx 131k) |
| --- | --- | --- |
| prefill | 21-25 tok/s | **29-35 tok/s** |
| decode | **19.6-19.8 tok/s** | 6.2-7.6 tok/s |
| warm resend | instant (prompt cache) | instant (prompt cache) |
| why | `--ram-experts-mib -1` keeps all experts in RAM | InkTier refuses the RAM copy at 16 GB; cold experts cost ~76 ms/tok on the CPU lane |

Same caveats as any cross-engine row: different quantisation (SQ-10 vs UD-Q3_K_XL) and
4x the context window. The decode gap is the MoE cold-expert path: PolyStrata's GGUF
stack runs its RAM-resident experts through faster CPU kernels than Strata's hybrid
lane on this DDR4-2667 i7-6700K. **For this box and this model family, PolyStrata stays
the serving choice for chat speed; Strata is the better prefiller and the only one that
will hold a 131k context.** PolyStrata's scheduled task `PolyStrataCLEVO` and its files
were not touched; the space-named base JSON is left pristine — the no-space file is what
the bat and the arms load.
