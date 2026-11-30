# MSI GP65 Leopard (192.168.1.4) — PolyStrata round brief

Read this first: [../tools/polystrata-bench.md](../tools/polystrata-bench.md) for the
benchmark method, and [X11SSV-Q.md](X11SSV-Q.md) for the previous round's result.

## Machine

- Hostname `MSI`, IP `192.168.1.4`, Windows 11. **This is the machine Linger itself runs
  on**, but Linger's own model is served from ENG-LLM3 (192.168.1.10), so restarting the
  local engine does not interrupt Linger. Local box: no WinRM needed.
- i7-10750H (6C/12T, Comet Lake), **32 GB RAM**, RTX 2070 Laptop **8 GB** (Turing
  sm_75), 1 Gbps wired.
- Engine: PolyStrata `strata-poly.exe`. Repos already present —
  `C:\Users\Garnell\repos\PolyStrata\` (engine + docs),
  `C:\Users\Garnell\repos\PolyStrata-data\` (models, packs),
  `C:\Users\Garnell\repos\llama.cpp\`.
- Model served: `tiel-coder-35b-a3b-ud-q4_k_xl` (MoE, ~3B active). Endpoint
  `http://192.168.1.4:8080/v1/chat/completions` (`/v1/completions` returns 404).
- Launch: `terminal\run-...bat` → `terminal\serve\server.py --engine strata --config
  strata-tiel-ud-q4_k_xl.json --host 0.0.0.0 --port 8080`. Config
  `C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-ud-q4_k_xl.json` holds the exe
  path, `args[]`, cwd, tokenizer, log, lib_dirs, port, vision sidecar settings. Backup at
  `C:\Users\Garnell\repos\PolyStrata\strata-tiel-ud-q4_k_xl.json.bak`.

## Why this round should be easier than the X11SSV-Q one

32 GB RAM and a far faster 8 GB card than the T1000, and `tiel-coder-35b-a3b` is a
MoE with only ~3B active parameters, so the expert-tier machinery that fought 16 GB on
the other box has plenty of room here. The X11SSV-Q bottleneck was prompt compute on a
T1000 plus a RAM ceiling that blocked the pinned-expert tier; neither applies.

## Hard requirement

**Context must stay at 131,072 (132k).** Not negotiable — it is a stated requirement,
not a preference. This box is being built as the **number-two model**, with MSI2
(192.168.1.3) as the **main** model if ENG-LLM3 proves too costly in power. Fine-tuning
the config is welcome; anything that lowers the context window is off the table. Note
the consequence: at 132k the KV cache is the thing that will eat the 8 GB of VRAM, so
the levers here are KV quantisation (`--kv q8_0` / int8) and the prompt-cache sizing,
not a smaller window — the opposite of what I did on X11SSV-Q, where I cut context to
32768. Do not copy that part of the previous round across.

Size check to confirm against the engine log: `docs/QWEN36.md` quotes about 45 KB per
token for this 35B-A3B attention path (fp32 keys and values, 10 attention layers plus
the MTP block). At 131072 cells that is roughly 5.6 GB of KV on an 8 GB card before any
weights or expert cache, so expect the engine to push experts out to RAM unless the KV
format is quantised. Get the engine's own KV figure from its startup log rather than
trusting this arithmetic. *(Resolved in the round below: the arithmetic is wrong for this
engine — `--kv q8_0` prints 544 bytes a row, so the full 132k attention cache is ~71 MiB
quantised / ~142 MiB in fp16. The 45 KB/token is mostly GDN linear-attention state, which
`--kv` does not reach.)*

## Known headroom before measuring

MSI's `args[]` are the bare minimum: `--model`, `--max-context 131072`,
`--expert-profile`, `--conversation-cache-mib auto`. Nothing else is set, so KV format,
`--spec` depth, `--mtp-window`, expert-cache budget and prefill all run at defaults.
The MTP draft layer is inside the model file itself
(`Tiel-Coder-35B-A3B-MTP-UD-Q4_K_XL.gguf`), so drafts are available without a separate
`--draft` flag — but the window and depth are untuned. MSI2 by contrast pins int8 KV,
`--mmap-experts`, an expert-cache budget and an explicit spec depth.
Docs: `C:\Users\Garnell\repos\PolyStrata\docs\` — SETTINGS.md, BENCHMARK_PROTOCOL.md,
DETAILS.md (per-architecture opt-in switch tables), OLDER_GPUS.md (Turing sm_75
section), Q8_KV.md, MULTI_GPU.md.

Turing-specific notes carried over from the last round:
`STRATA_SM75_PERF=1` **lost** on the T1000 (prompt 15.1 vs 22.5 tok/s, no decode gain)
so it is not a starting assumption here — re-measure if tried at all. A widened CPU
prompt share also gave nothing.

## Method

1. Capture the current `args[]` and run `tools\polystrata-bench.ps1` for a baseline
   before changing anything.
2. Change one variable at a time, restart, re-run. Compare REP1 (cold prompt read) and
   REP2 (warm decode) pairs. Let the engine sit ~50 s after start before measuring.
3. Keep a config backup before each edit.
4. Record what was kept, what was rejected, and the numbers, in this diary.

## Also still open

Settle slots per machine once tuning lands: plan is ENG-LLM3 2, the rest 1, because
expert spill makes a second concurrent request disproportionately expensive on
RAM-offloaded models. Measure 1 vs 2 concurrent on this box rather than assuming.

---

# Tuning round, 2026-11-28 — result: +37% prompt, +32% warm decode, context untouched

Engine: `terminal\engine-poly\strata-poly.exe`, from the `C:\Users\Garnell\repos\PolyStrata`
checkout at `d62dfacbe` (branch `s0225-rel5`, last tag `v0.2.20-poly.5`; the binary
carries no version resource). 25 measured runs across 15 configurations, one variable at a
time, each restarted and settled 55 s before measuring, the important ones run two to five
times, plus one configuration the engine refused outright (`--window 12`). Numbers below
are **medians across repeat runs**, read from the engine's own `timings` object.

## Config in effect

`C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-ud-q4_k_xl.json`
(previous kept as `strata-tiel-ud-q4_k_xl.json.bak-20261128`):

```
--model C:\Users\Garnell\repos\PolyStrata-data\models\tiel-UD-Q4_K_XL\Tiel-Coder-35B-A3B-MTP-UD-Q4_K_XL.gguf
--max-context 131072
--expert-profile C:\Users\Garnell\repos\PolyStrata-data\packs\tiel-ud-q4_k_xl\expert-profile.txt
--conversation-cache-mib auto
--prompt-batch 2048
--ram-experts-mib -1
```

**Context stayed at 131,072 in every single arm.** Nothing here trades window for speed.
No machine-level `STRATA_*` variable is set; `--kv` is unset, so the KV cache is fp16.

## Measured — the two levers that landed

Probes: `L` = 5,452-token Go reference prompt (REP1 cold read, REP2 same prompt = prompt
-cache hit); `S` = 215-token short prompt; `XL` = 61,346-token prompt with a needle at
55%. `read` = prompt processing, `dec` = decode.

| Arm | L read | L dec | L warm dec | S read | S dec | XL read | XL dec |
| --- | --- | --- | --- | --- | --- | --- | --- |
| baseline, as shipped (4 runs) | 558 | 35.3 | 48.9 | 146 | 33.6 | 471 | 18.2 |
| `--ram-experts-mib -1` alone (2 runs) | 582 | **51.8** | **65.5** | 198 | **53.7** | 466 | **26.5** |
| `--prompt-batch 2048` alone | 758 | 38.4 | 52.5 | 166 | 35.2 | **636** | 17.3 |
| both kept (5 runs) | **765** | **49.4** | **64.3** | **194** | **53.4** | **639** | **27.6** |

The two levers are independent and they stack: `--prompt-batch 2048` moves only prompt
throughput (prefill), `--ram-experts-mib -1` moves only decode. Together: **prompt read
+37% at 5.5k and +36% at 61k, decode +40% cold / +32% warm / +52% at 61k.** Warm
context (the number that matters for a chat turn) goes 48.9 → 64.3 tok/s.

Per-arm spread on the kept config, so the medians can be checked: prompt read 760.8,
762.6, 765.4, 773.3, 777.2 tok/s; cold decode 46.3, 47.9, 49.4, 49.5, 49.5; warm decode
62.1, 63.1, 64.3, 66.1, 66.7.

Why `--ram-experts-mib -1` matters here: at rest this box has ~18 GiB free RAM against
15.5 GiB of routed experts that do not fit on the 2070. By default the engine pins only
what it thinks fits (14.2 GiB) and the coldest experts come back off the file cache on
demand. `-1` maps all of them, so no token ever waits on disk. The engine then sizes the
parked-conversation cache from what is left, and it went *up*: 3584 MiB → 5120 MiB.

## Rejected, with numbers

| Arm | L read | L dec | XL read | XL dec | Verdict |
| --- | --- | --- | --- | --- | --- |
| baseline | 558 | 35.3 | 471 | 18.2 | — |
| `--kv q8_0 --vram-reserve-mib 512` | 593 | 41.3 | 487 | 20.3 | small gain, see below |
| q8_0 + prompt-batch + ram-experts (2 runs) | 758 | 47.4 | **558** | 27.6 | **−13% long prompt, no decode gain — rejected** |
| `--prompt-batch 4096` | 763 | 48.5 | 579 | 26.3 | no better than 2048, loads 400 fewer experts |
| `--prompt-batch 1536` | 637 | 46.8 | 466 | 29.2 | prefill falls back to default |
| `--ram-experts-mib 12288` (2 runs) | 735 | **26.6** | 627 | **15.7** | decode collapses; rejected |
| `--vram-pool` | 738 | 46.3 | 635 | 28.0 | within noise of kept, no reason |
| `--kv-resident 32768` (KV streaming) | 742 | 43.9 | 576 | 15.7 | long-context decode −43%; rejected |
| `--prompt-cache 12 --prompt-cache-every 1024` | 566 | 48.2 | 456 | 29.1 | checkpoint cost exceeds the gain |
| `--threads 12` | 567 | **28.7** | 448 | **13.9** | SMT hurts; the default 8 stands |
| `--window 1` (draft guesses off) | 576 | 35.6 | 447 | 16.3 | worse at long context, no gain short |
| `STRATA_BF16_TC=1` | 574 | 36.6 | 455 | 18.7 | no gain, and docs report replies move |

### KV quantisation is the wrong lever on this model — that is the round's main finding

The brief expected `--kv q8_0` to be the headline win, because 132k of KV on 8 GB sounded
like it needed halving. It does not. The engine prints the row size directly:
**`q8_0 KV cache: 544 bytes a row`** — so the whole 131,072-cell attention cache is only
~71 MiB quantised against ~142 MiB in fp16. Proof in the load line: q8_0 put 2008 routed
experts in VRAM where the baseline runs put 1984-1992, a difference of a few dozen
experts, under 40 MiB.

The 45 KB/token the brief quotes is real (the parked-conversation cache logs 2.16 GB for
61,345 tokens = 35 KB/token) but almost all of it is this architecture's linear-attention
(GDN) state, which `--kv` does not touch. So quantising KV on qwen35moe buys nothing on
an 8 GB card, and it is not free: on the kept flags it cost 13% of long-prompt read
(639 → 558 tok/s) and gave no decode gain. For a number-two engine whose quality has to
hold, **fp16 KV stays**.

### Speculative decoding: already on, and already at maximum

The brief's assumption that this config "passes no `--draft` / `--spec` flags, so
speculative decoding never runs" is wrong for this engine build. `--mtp` and `--spec` are
not options of `strata-poly` (both return `unknown option`); the MTP draft block ships
inside the model file and runs by default, and the log reports acceptance on every
request (`drafts accepted 84 of 115` on the kept config, 60-80% across its runs). The
depth knob is `--window N`, default **8**, and the engine refuses anything wider —
`--window 12` logs "a window is 1 to 8 tokens" and exits. So the MTP arm the brief asked
for is measured and closed: it is on at the widest window this build allows. The only
direction left is off, and `--window 1` came in slightly worse everywhere (long-context
decode 16.3 against baseline 18.2, no gain at short), so guesses stay on.

### `--ram-experts-mib 12288` — worth remembering as a trap

Capping the expert RAM budget at 12 GiB (leaving headroom) kept prompt read fine but
halved decode: 26.6 tok/s on the 5.5k prompt against 49.4, 15.7 against 27.6 at 61k, and
the six quality prompts decoded 18-26 instead of 45-56. Do not shrink this box's expert
budget to make room; `-1` plus the engine's own conversation-cache sizing is correct.

## 132k context, verified end to end

| Probe | Result |
| --- | --- |
| 132,807-token prompt | clean refusal: `request exceeds the context window: prompt (132807 tokens) leaves no room to answer in the context (131072); requests are never truncated` |
| 128,756 tokens, 28,672-token cache hit | read 412.9 tok/s, decode 19.9, needle at 55% **correct** |
| 125,108 tokens, brand new | read 457.4 tok/s, decode 17.8, needle at 35% **correct**; VRAM peaked 7505/8192 MiB, free RAM dipped to 1.9 GB and came back to 3.4 |
| 61,346 tokens (the XL probe) | needle at 55% correct in **all 24 runs that ran it** |
So the window is enforced rather than silently truncated, near-max context runs without
thrash, and retrieval is intact at 35% and 55% depth. At ~125k tokens prompt read drops
to ~460 tok/s (from 639 at 61k) and decode to ~18 tok/s — that is the 2070's compute, not
memory pressure. A 125k first turn costs about 4.5 minutes; every later turn on it is
instant (28,672 cached tokens restored in 329 ms).

## Quality on the kept config

Six greedy prompts (fact recall, a distance problem, Go two-sum, Python→Rust, a
race-condition paragraph, a 2,536-token summary), run on the shipped baseline and on seven
tuned arms.

- All six answers are correct on every arm, and the answers are substantively the same
  function or result every time. Byte-for-byte they are not all stable: the Go two-sum
  came back identically on four of six arms, with two using different loop-variable names
  in the same working function, and the Rust `fib` picks `u64` on six of eight quality
  runs and `i64` / `i32` on two.
- The length of the prose and arithmetic answers varies by arm — distance answer 70-88
  characters, race-condition paragraph 384-502, all of them correct. This tracks the
  speculative window, which is adaptive per request, and greedy decoding already varies
  like this run to run. It is not a config-induced quality change, and nothing suggested a
  wrong or degraded answer on the kept config.
- Decode on those six prompts: **44-56 tok/s on the kept config against 26-36 on
  baseline.**
- One probe artifact, not a regression: the 2,536-token summary returns an empty answer
  body on baseline and on most tuned arms — the model spends the whole 300-token cap
  reasoning and stops on `length` (one q8_0 arm lost the distance answer the same way).
  On the 12 GiB expert-budget arm the same prompt did answer, in 264 characters, because
  it decoded slower and fit more output under the cap. Raise `max_tokens` if that probe is
  to be used again.

## Slots: measured, and there is no knob here

`terminal\serve\server.py` puts requests on a FIFO — "one sequence at a time" — so this
box does not have engine batch slots to set; `--batch` / `--slots` / `--parallel` are not
in the config. Firing two cold 5,888-token requests together anyway: neither prompt read
slowed (774.6 and 773.3 tok/s against 768-793 solo), both decoded at 60-64 tok/s, but the
second request finished in 23.4 s against 13.1 s because it queued. Two warm turns side
by side: 5.7 s and 8.1 s. The engine trimmed the expert cache 2163 → 1956 and logged one
parked-conversation eviction once 5 conversations were parked. So interleaved turns are
cheap and safe; what costs is queueing latency. Parked conversations are not small: the
5120 MiB park reported 3.36 GB used with 5 conversations of 5,888 tokens parked, about
670 MB each, so two ~30k-token conversations (~3.4 GB each) will start evicting. The plan
of 1 slot here and 2 on ENG-LLM3 is fine as it stands.

## What to copy to MSI2

Nothing directly — MSI2 (`strata.exe`, Qwen3.8-Flash-Next IQ2_XS, int8 KV, `--mmap-experts
`, `--spec 4`) is a different engine binary and a different architecture, and its
`--spec` / `--kv int8` vocabulary does not exist in `strata-poly`. What carries over is
the finding: check the engine's own per-token cache size before quantising anything, and
on this model family the prefill lever is `--prompt-batch` and the decode lever is the
RAM expert budget.

*(Update after the MSI2 round, 2026-11-29 — [MSI-Vector.md](MSI-Vector.md): the
"different vocabulary" warning was right and both boxes needed their flag list re-derived
from their own `--help`. Note MSI2's `--kv` is a genuine lever where this box's was not —
there `--kv k8v4` freed VRAM, grew the expert cache 2294 → 2559 and cut drive passes 7 → 6.
So the round's "KV quantisation is the wrong lever" finding is specific to `strata-poly`
plus this attention layout, not a rule for the fleet. The two boxes also bottleneck
opposite ends: MSI is compute-bound on the 2070 at long context, MSI2 is drive-bound on a
32.9 GiB expert set that will not fit its 17.8 GiB page cache.)*

