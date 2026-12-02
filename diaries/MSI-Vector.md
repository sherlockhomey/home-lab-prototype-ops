# 📓 Diary: MSI Vector - AI Network Fabric Path

**Subject:** High-Performance Computing (HPC) & AI Network Automation
**Role:** The AI Network Engineer (The "Fabric" Manager)
**Primary Objective:** Transitioning from traditional "North-South" campus networking to high-bandwidth, self-healing "East-West" AI fabrics.

---

## 🧭 Phase 1: The "Crawl" (Environment & Connectivity)

### The Architectural Why: "Headless" Foundation
The foundational objective was building a stable Linux-based network emulation environment on Windows using WSL2 and Containerlab. In a production AI datacenter, physical access is rare; mastering the "headless" CLI environment is the first prerequisite for the AI Network Engineer role.

### The Mechanical How (Cheat Sheet)

| Task | Command / Action | Purpose |
| :--- | :--- | :--- |
| **Verify WSL** | `wsl --list --verbose` | Ensure WSL2 is active for Docker compatibility. |
| **Start Service** | `sudo service docker start` | Initialize the Docker daemon natively in Ubuntu. |
| **Deploy Lab** | `sudo clab deploy --topo clos.clab.yml` | Instantiate the virtual Leaf-Spine topology. |
| **Access Router** | `docker exec -it <node> vtysh` | Access the FRR routing engine CLI. |

---

## 🤖 Phase 2: The "Walk" (Underlay & BGP Unnumbered)

### The Architectural Why: The Clos Topology
Traditional 3-tier architectures using Spanning Tree Protocol (STP) are discarded in AI fabrics because they block redundant links to prevent loops. We implemented a **Leaf-Spine (Clos)** architecture where **ECMP (Equal Cost Multi-Pathing)** keeps every link active to maximize bandwidth.

By using **BGP Unnumbered**, we eliminated manual IP management for switch-to-switch links, allowing the fabric to self-discover neighbors via IPv6 Link-Local addresses.

### The Mechanical How (Cheat Sheet)

| Concept | Implementation | Role |
| :--- | :--- | :--- |
| **Loopbacks** | `11.11.11.11/32` | Acts as the stable "identity" anchor for the router. |
| **Unnumbered BGP**| `neighbor ethX interface remote-as external` | Peers via physical ports instead of IP addresses. |
| **Multipath** | `maximum-paths 2` | Enables load-balancing across both Spines simultaneously. |

### Mermaid Flow Charts 

## 1. Level 3: The "Mini-Fabric" (BGP Peering)
This was our first step into dynamic routing, showing a simple daisy-chain connection between two Leaf routers.

graph LR
   
    subgraph Clients
    PC1(PC1<br/>192.168.1.2)
    PC2(PC2<br/>192.168.2.2)
    end

    subgraph Fabric
    Leaf1(Leaf1<br/>ASN 65001)
    Leaf2(Leaf2<br/>ASN 65002)
    end

    PC1 ---|eth1| Leaf1
    Leaf1 ---|eth2: 10.0.0.1| Leaf2
    Leaf2 ---|eth1| PC2
    Leaf1 -.->|BGP| Leaf2

## 2. Level 4/5: The 2x2 Clos (Leaf-Spine) Physical Topology
This diagram reflects the "cross-hatch" pattern required for redundancy, where every Leaf connects to every Spine.

graph TD
   
    subgraph Spines
    Spine1[Spine1]
    Spine2[Spine2]
    end

    subgraph Leaves
    Leaf1[Leaf1]
    Leaf2[Leaf2]
    end

    subgraph Endpoints
    PC1(PC1)
    PC2(PC2)
    end

    %% Leaf 1 Connections
    Leaf1 ---|eth2| Spine1
    Leaf1 ---|eth3| Spine2
    
    %% Leaf 2 Connections
    Leaf2 ---|eth2| Spine1
    Leaf2 ---|eth3| Spine2

    %% PC Connections
    PC1 ---|eth1| Leaf1
    PC2 ---|eth1| Leaf2
---

## 🚀 Phase 3: The "Run" (EVPN-VXLAN Overlay)

### The Architectural Why: The "Magic Tunnel"
AI servers often require "Layer 2 Adjacency" (same subnet) even when separated by a routed fabric. We used **VXLAN** as a virtual teleporter to wrap Layer 2 frames inside Layer 3 packets. **EVPN** acts as the control plane "brain," sharing MAC addresses via BGP to prevent unnecessary broadcast traffic.

### The EVPN "Brain"
* **Type-2 Routes:** A shared "Phone Book" telling the fabric exactly which Leaf a specific MAC address lives behind.
* **Type-3 Routes:** A "Group Chat" that handles broadcast traffic (like ARP) so PC1 can find PC2 across the routers.

### Mermaid Flow Chart

## 3. Level 7: The Master Map (IP Fabric with EVPN-VXLAN)
This is the complete logical topology including the loopback IDs (VTEPs), ASNs, and the dual-layer (Underlay/Overlay) logic we implemented for the AI fabric.

graph TD
    
    subgraph "Spines (Route Reflectors)"
    S1["Spine1 (1.1.1.1)<br/>ASN 65021"]
    S2["Spine2 (2.2.2.2)<br/>ASN 65022"]
    end

    subgraph "Leaves (VTEPs)"
    L1["Leaf1 (11.11.11.11)<br/>ASN 65011"]
    L2["Leaf2 (22.22.22.22)<br/>ASN 65012"]
    end

    subgraph "Subnet: 192.168.1.0/24"
    P1(PC1)
    P2(PC2)
    end

    %% Underlay (Physical BGP)
    L1 === S1
    L1 === S2
    L2 === S1
    L2 === S2

    %% Overlay (VXLAN Tunnel)
    L1 -.->|VXLAN VNI 10| L2

    %% Client Links
    P1 --- L1
    P2 --- L2
---

## 🚨 Phase 4: The "War Room" (Failure Analysis)

### Failure 1: The PPA "NoneType" Error
* **Symptom:** `AttributeError: 'NoneType' object has no attribute 'people'` during Ansible installation via PPA.
* **Diagnosis:** A broken upstream dependency in the Ubuntu library used for PPA management within WSL.
* **The Cure:** Bypassed the PPA entirely and shifted to `pipx` for a clean, user-space Ansible installation.

### Failure 2: The "Split-Brain" Route
* **Symptom:** PC1 could not ping PC2 despite the BGP fabric being "UP."
* **Diagnosis:** The PC was trying to exit through the **Management Door** (eth0/Docker) instead of the **Data Door** (eth1/Leaf1).
* **The Cure:** Used `ip route del default` to remove the management gateway and forced traffic through the Leaf switch.

### Failure 3: The Ansible Collection "Phantom"
* **Symptom:** Ansible playbook failed with `couldn't resolve module/action 'frr_config'`.
* **Diagnosis:** Namespace mismatch; Ansible 2.16+ requires collections to be nested specifically inside an `ansible_collections` folder.
* **The Cure:** Purged the system installation, reinstalled via `pipx`, and forced collections into the standard `~/.ansible/collections` path.

---

## 🧠 Part 5: Key Jargon Glossary

* **Underlay:** The physical routing layer (BGP/IPv6) providing reachability between switches.
* **Overlay:** The virtual tunnel layer (VXLAN) where actual AI server traffic lives.
* **VTEP:** Virtual Tunnel End Point; the "entrance/exit" of the VXLAN tunnel.
* **ECMP:** Equal Cost Multi-Pathing; using multiple links for traffic simultaneously to maximize bandwidth.

Pivot Milestone: Migrated simulation environment to Clevo P65 (32GB RAM).
Challenge: Encountered "Binary Phantom" where ansible command was missing after install.
Resolution: Switched to pipx install ansible-core to prioritize the engine binaries. Rebuilt router-config/daemons manually to initialize routing services.

---

# MSI2 serving round, 2026-11-29 — PolyStrata arm sweep: one flag kept (`--kv k8v4`), and the box is drive-bound

Read this first: [../tools/polystrata-bench.md](../tools/polystrata-bench.md) for the method
and [../tools/polystrata-arm-harness.md](../tools/polystrata-arm-harness.md) for the harness.
This box runs a **different engine binary and a different architecture** than MSI-GP65, so
neither round's flag list carries over — each was re-derived from its own `--help`.

## Machine and engine, as measured

- Hostname `MSI2`, IP `192.168.1.3`, Windows 11 Pro 10.0.26200, WinRM reachable from MSI
  (192.168.1.4). RTX 5070 Ti Laptop **12 GiB**, Ryzen 9 8940HX (16C/32T), **31.2 GiB RAM**,
  Micron 2500 1 TB NVMe, driver 616.56, CUDA 13.4.
- Model: `qwen3.8-flash-next-gsq-rco-iq2_xs`, 63.3 GiB in 2 shards, context **131,072**.
- Engine `terminal\engine\strata.exe` (not `strata-poly`). Launch:
  `terminal\run-iq2_xs.bat` → `serve\server.py --engine strata --config strata-iq2_xs.json
  --host 192.168.1.3 --port 8080`. Config `terminal\strata-iq2_xs.json`,
  log `terminal\strata-iq2_xs.log`.
- **The server binds the LAN address, not loopback.** Probes to `127.0.0.1:8080` fail;
  use `http://192.168.1.3:8080/v1/chat/completions`.

### Two traps in the serve layer, both cost real measurement time

1. **The JSON's `"args"` is not what runs.** `engine_args()` rebuilds them from the serve
   layer's own model record on every start, so hand-edits to `"args"` are silently
   discarded. The live engine was running `--draft dflash2 --spec 6 --draft-conf 0.8`
   while the file said `--spec 4 --mtp <rt>` — and the `--mtp rt` path does not exist in
   this build at all. The only durable override is **`"user_args"`**
   (`strata_control/user_args.py`): merged over the generated args at every start, "for the
   same flag the person's value wins".
2. **A stale serve layer keeps respawning the engine with base args.** Any stop/kill filter
   must match `server\.py` in the command line, not a config filename — arm configs use
   different names and survive a filter written against the base one.

Guard adopted for this round: before probing, read `Win32_Process` for `strata.exe` and
assert every arm flag is present and `--max-context 131072` is intact; abort the arm if not.
That guard is what exposed trap 1 and 2. Without it, the first batch of four "arms" all ran
base flags and produced four identical columns.

## The finding that frames everything else: this box is at the NVMe ceiling

The engine's own prefill plan, at rest:

```
strata: prefill plan: chunk 5376, ring 96 kept: file set 32.9 GiB does not fit the page
  cache 17.8 GiB -> about 247.1 GB read from the drive per 32768-token prompt (7 chunks);
  no option does better (the set cannot fit: fewest passes win)
```

Drive measured directly on MSI2 (reads only, `WriteThrough` + forward seeks to defeat the
system cache — `tools/polystrata-arm-msi2/drive-read.ps1`):

| Pattern | Sustained |
| --- | --- |
| sequential, 4 MiB blocks | **1.74 GiB/s** |
| scattered 1.34 MiB reads (expert-blob size: 33 GiB / 24576 blobs) | **0.60 GiB/s** |
| scattered 1.34 MiB, 4 reads per seek | 1.16 GiB/s |

A 128,619-token prompt is ~4 × 32,768-token chunks, so ~988 GB of drive reads. Base arm:
608.9 s → **1.62 GB/s, about 93% of the drive's sequential ceiling.** There is no prefill
headroom left to reclaim, which is why every prefill-path arm measured flat. **No flag on
this box makes a cold long prompt meaningfully faster.**

The size of the RAM gap, from our own repo: `docs/bench-results/2026-11-02-community-rtx-
5070-ti-qwen3-8-flash-next-iq2-xs` is the same model on a similar GPU with **63.9 GiB RAM**
and gets **1491.9 tok/s on a 4K prompt**. MSI2 gets ~106 tok/s on the same probe. At 64 GiB
the 32.9 GiB expert set fits the page cache and those 7 passes collapse to one. That is the
whole gap, and it is a hardware answer, not a config one. (The 2026-11-25 community entry
is MSI2's own run, same box — it shows 76.1 tok/s fresh 4K and 527-1740 tok/s on 16K, the
spread being whether the expert set happened to be cached.)

## Kept: `--kv k8v4`

Smaller KV freed VRAM and the expert cache claimed it immediately:

| | before (`--kv int8`) | after (`--kv k8v4`) |
| --- | ---: | ---: |
| resident experts | 2294 | **2559** (+11.6%) |
| expert cache VRAM | 3.10 GiB | 3.45 GiB |
| prefill chunk | 5376 | **5888** |
| drive passes per 32k prompt | 7 | **6** |
| drive reads per 32k prompt | 247.1 GB | **211.0 GB** (−15%) |
| VRAM free with everything loaded | 1330 MiB | 1328 MiB |

Probes: `L1` 5,315-token cold / `L2` `L3` same prompt resent / `Lfresh` fresh 5.3k /
`S` 78-token short / `XL1` **128,619-token cold** prompt with a `LANTERN` needle at 55% /
`XL2` same prompt resent. Each important arm run twice.

| Probe | base | base (2nd) | k8v4 | k8v4 (2nd) |
| --- | ---: | ---: | ---: | ---: |
| XL cold wall (s) | 608.9 | 612.7 | **532.1** | 584.7 |
| XL cold read (tok/s) | 211.2 | 209.9 | **241.7** | 220.0 |
| XL warm read (s) | 0.1 | 0.1 | 0.1 | 0.1 |
| XL warm decode (tok/s) | 30.8 | 37.1 | **51.6** | 44.2 |
| 5.3k warm decode (tok/s) | 52.1 | 50.3 | **59.1** | 56.3 |
| 5.3k cold read (tok/s) | 106.3 | 98.5 | 109.5 | 105.7 |

Honest reading: **~8-13% on cold long prompts** (the mechanism is unambiguous — 15% fewer
gigabytes off a drive-bound path — but the spread between repeats is wide), and a real but
noisy warm-decode gain. Run-to-run spread across all arms was 532 s to 1410 s on XL1, so
single-sample differences under ~15% on this box are not real.

### Numerics check, because this is the fleet's main model

- Quality A/B through the same restart path, six greedy prompts (fact / arithmetic / Go /
  Python→Rust / prose / long-context risk): **identical answers on all six**, `q1` exact,
  `q2` 214.5 km both, race-condition paragraph near-verbatim both.
- 128k needle recall: **correct in 19 of 19 arms**, every depth and every KV setting.
- Not a formal eval. A harder eval gate over both arms is ~40 min of box time if wanted.

## Rejected, with numbers

| Arm | XL cold wall (s) | XL warm dec | Verdict |
| --- | ---: | ---: | --- |
| `base` | 608.9 / 612.7 | 30.8 / 37.1 | control |
| `--kv k8v4` | **532.1 / 584.7** | 51.6 / 44.2 | **kept** |
| `--expert-cache-per-layer` (with k8v4) | 548.4 | 40.3 | within noise of k8v4, no reason |
| `--conversation-cache-mib 0`, `--prompt-cache 1`, both | 575.1 / 572.4 / 542.6 | 12.3 / 23.7 / 42.6 | neutral; freeing parked-conversation RAM did **not** grow the page cache (17.7 → 17.8 GiB) — the engine sets that budget, not the OS |
| `--conversation-cache-min-free-mib 512` | 627.4 | 49.5 | neutral; parking shortfall shrank 2584 → 559 MiB but still refused (free RAM genuinely ~0.3 GiB mid-probe) |
| `--host-core last` | 586.5 | 14.8 | no gain |
| `STRATA_NV_CHUNK=16`, `STRATA_PREFILL_CPU_SHARE`, both | 601.7 / 633.6 / 606.3 | 49.5 / 44.2 / 50.0 | **prefill plan byte-identical** (chunk 5376, 247 GB, 7 passes). Expected: the plan already says no option does better. The CPU share is also **already ON by default** for chunks ≤3584 tokens, so that arm pushed on an open door |
| `STRATA_PF_SMALL=0` | **1410.8** | 44.2 | **2.3× worse. Do not use** |
| `--kv-grow` | 1001.7 | **10.0** | 64% slower cold, warm decode collapses |
| `--expert-cache 3072` / `4096` | 992.4 / 934.8 | 43.3 / 38.8 | **the trap of the round**: the plan *improves* (4 chunks, 139.8 GB!) but wall time gets worse — borrowed VRAM shrinks the page cache 17.7 → 16.7 GiB — and 4096 leaves **130 MiB VRAM free, engine logs "LOW: requests may stall"**. The plan optimises bytes; the box pays in thrash. Leave `--expert-cache auto` |
| `--draft-conf 0.6` | 611.0 | **16.2** | keep 0.8 |
| `--draft-cap 8` | — | — | no gain over the default cap of 6 on Windows |

Speculation is already at its practical maximum: the live dflash2 drafter with
`--spec 6 --draft-conf 0.8 --draft-fallback none` beat every variant tried. The drafter
pack is `PolyStrata-data\dflash2\qwen3.8-flash-next-dflash2.q4_0.pack` + `draft_vocab.bin`.

## 132k context, verified end to end

| Probe | Result |
| --- | --- |
| 138,209-token prompt | refused in 0.2 s: `request exceeds the context window: prompt (138209 tokens) leaves no room to answer in the context (131072)` — enforcement, not silent truncation |
| 128,619 tokens, cold | read 220-242 tok/s, needle at 55% correct |
| 128,619 tokens, resent | read 0.1 s (128,614 of 128,619 cached), decode 44-52 tok/s |
| needle, all arms | **19 / 19 correct** |

An earlier "OVER132k ACCEPTED" reading was a harness artifact (`Record()` writes into the
pipeline, so the count check was meaningless). Reading the raw curl response showed a
correct refusal. Fix the harness before believing a context violation.

## Config now in effect

`C:\Users\Garnell\repos\PolyStrata\terminal\strata-iq2_xs.json`, previous kept as
`strata-iq2_xs.json.bak-k8v4`. The change is **one entry in `"user_args"`**, never in
`"args"`:

```json
"user_args": [ "--kv", "k8v4" ]
```

Verified off the live `strata.exe` command line after restart — single `--kv k8v4` (no
leftover `--kv int8`), `--max-context 131072`, `--expert-cache auto`, `--prefill auto`,
`--draft dflash2 --spec 6 --draft-conf 0.8`, `--mmap-experts --vision`, expert cache 2559
slots, prefill plan 6 chunks / 211.0 GB, 1328 MiB VRAM free, health check answering.

Arm harness for this box lives on MSI2 at `C:\Users\Garnell\playground\msi2-arm\`
(`run-arm-v3.ps1` with the live-args guard, `make-arm.ps1`, `make-arm-env.ps1` for arms
that set engine env vars via the config's `"env"` block, per-arm `bench.json` /
`engine-log.txt` / `needle.txt` / `quality.json`, batch logs 1b / 3 / 4 / 5 / 6 / 7), with
copies in this repo under `tools/polystrata-arm-msi2/`.

## What is left on this box

1. **RAM.** 32.9 GiB of expert files against 17.8 GiB of page cache. At 64 GiB the set
   fits and the repeat reads stop; that is the 14× prompt-speed difference from the
   63.9 GiB box above. Board has 2 slots and is at 32 GB, so this is the upgrade.
2. A faster NVMe only if RAM stays at 32 GB, and it buys less: already drive-bound at
   ~93% of sequential, so it scales the floor rather than removing the passes.
3. If neither happens, lean on the warm path: a resent 128k prompt reads in 0.1 s and
   decodes 44-52 tok/s, so agent loops that resend a conversation sit in a completely
   different regime from a cold 128k first turn (~9 minutes).

---

# MSI2 serving round, 2026-12-01 — PolyStrata RAM-offload sweep: the 6× prefill win is real, and it is bought with free RAM

Same harness, same box, same model as the 2026-11-29 entry
([../tools/polystrata-bench.md](../tools/polystrata-bench.md),
[../tools/polystrata-arm-harness.md](../tools/polystrata-arm-harness.md)). Two questions,
both left open by the last round, because this box is drive-bound at ~583 MB/s effective:

1. Can a **RAM copy of the experts** (pinned arena, mapped view closed) break the drive
   ceiling? The 63.9 GiB box gets its speed from exactly that.
2. Where is the **VRAM expert-cache knee** — does raising `--expert-cache` above the auto
   2565 slots buy anything?

Four + three + two arms, all with `--kv k8v4`, `--max-context 131072`, the live dflash2
drafter, XL = 128,619 tokens with a `LANTERN 4711` needle at 55%. **Needle correct in every
arm of every batch (9/9).** Serving was stopped for the whole sweep (user-approved).

## 1. The RAM copy: 6× on prefill, reproducible

| arm | RAM copy of experts | XL1 read tok/s | XL1 s/32k | XL1 decode | XL2 (128k resent) |
| --- | --- | --- | --- | --- | --- |
| `rb-base` (mapped view, auto) | none | 227 | 144.6 | 9.7 | 2.7 s, 47.0 tok/s |
| `rb6` | 6 GiB | ~226 | 223.4 | — | — |
| `rb10` | 10 GiB | **1328** | **23.4** | 20.4 | re-read 128k (anomaly) |
| `rb10rep` | 10 GiB | **1333** | **24.6** | 15.9 | 0.2 s, 128,614 cached, 20.7 |
| `rb14` | 14 GiB | 1016 | 31.9 | 26.8 | re-read 119.9 s (anomaly) |
| `rb14rep` | 14 GiB | 1021 | 32.1 | 26.8 | 0.2 s, 128,614 cached, 29.6 |

- **The win reproduces** (23.4 → 24.6 s/32k, 1328 → 1333 tok/s) and the needle still lands.
- **The anomalies did not.** Both batch8 "warm 128k reuse lost" results were single-shot:
  the reruns cached 128,614 of 128,619 tokens and answered in 4-6 s. Do not book a defect
  from one sample.
- **The ranking flipped on rerun**: 10 GiB is the faster prefill, 14 GiB the faster decode
  (XL1 26.8 vs 15.9 tok/s, Lfresh 39.5 vs 26.5). Pick by workload, not by size.
- Why 6 GiB is *worse than base*: the pinned copy is what kills the OS page cache. Once the
  copy eats the headroom, `platform::file_cache_keeps(avail, arena_bytes, read_bytes)`
  fails, the plan prints `0.0 GiB available for the page cache (the file tier reads
  unbuffered: none)`, and the experts that are *not* in the copy stream at the drive's
  ~1.5 GB/s with no cache behind them (`engine/src/core/expert_source.cpp:999-1035`:
  "the mapped view of the experts is closed before startup load"). 10 GiB is where enough
  of the hot expert set is inside the copy that the unbuffered path stops mattering.
- Cost: **10-14 GiB of RAM is pinned**, so free RAM during an XL prompt drops to ~10 GB
  (rb10) or 6-7 GB (rb14) on a 31.2 GiB box. The mapped-view arms instead let the OS cache
  grow to ~23.8 GB and report 0.3 GB free — the same pressure, held by the OS rather than
  by the process.
- The planner's own arithmetic is pessimistic on this box and should not be quoted as a
  measurement: it predicted `211.0 GB read from the drive per 32768-token prompt` for base
  where the streamed amount was ~16.3 GB, and it sizes the page-cache input from free RAM
  rather than from what the cache actually grows to.

## 2. The VRAM expert-cache knee sits just above 4.0 GiB

`--expert-cache` swept up from the auto 2565 slots (3.45 GiB), mapped view left on:

| arm | GPU caches | XL1 s/32k | XL1 decode | XL2 (128k resent) | L1 decode | S decode |
| --- | --- | --- | --- | --- | --- | --- |
| `rb-base` (auto 2565) | 3.45 GiB | 144.6 | 9.7 | 2.7 s, 47.0 | 11.1 | 24.8 |
| `ec2688` | 3.8 GiB | 144.3 | 10.2 | 2.7 s, 50.0 | 14.2 | 24.8 |
| `ec2816` | 4.0 GiB | 141.3 | 9.6 | 5.5 s, 22.6 | 10.1 | 11.6 |
| `ec2944` | 4.1 GiB | **268.8** | 10.5 | **1092.6 s — cold, `CachedTok 0`** | 12.0 | 25.3 |

- Prefill is **flat at 141-145 s/32k** across 3.45→4.0 GiB: the VRAM cache buys decode, not
  prefill (decode expert-cache hit rate 41-54% → 71-73%; L3 45.2 → 66.8 tok/s).
- One notch past that, the engine gives up the structures that make XL prompts fast, both
  visible in `terminal\strata-iq2_xs.log`:
  `layer-major off for this prompt: no VRAM for a super-chunk on CUDA0 (556 MiB free; the
  smallest, 14292 tokens, needs 772 MiB with the 96 MiB margin)` and
  `conversation cache: skip parking (physical RAM admission; need 227 MiB plus 2560 MiB
  floor, 303 MiB available)`. Prefill +86%, and the 128k resend re-reads the whole context.
- `ec2944`'s arm wall was 53 min (XL1 1071.9 s + XL2 1092.6 s, both cold) against ~15-18 min
  for every other arm. That is the cost of running one probe past the knee.
- Do not read `ec2816` as "free 21% win": its XL2/S decode dropped while `ec2688`'s rose,
  with one sample each. The defensible statement is: **stay at or below the auto cache, or
  +123 slots; do not chase VRAM for prefill.**

## 3. Answer quality: the resident budget changes nothing, and two prompts are broken in every arm

batch8 and batch9 ran **without** the `-Quality` switch, so the config that looked fastest had
no answer-quality evidence. A third batch fixed that: `basequal` = the live serving config
(auto caches, `--kv k8v4`) run end to end with `-Quality`. Its bench row matches rb-base
within noise — XL1 **148.9 s/32k**, XL2 resend 3.2 s / 39.5 tok/s — so it is a fair reference.

Six probes (`q1_fact` exact-string, `q2_math` word problem, `q3_code` Go two-sum, `q4_rust`
Python→Rust, `q5_prose` three-sentence explanation, `q6_sum` two-sentence summary of a 2,399-token
Go passage), run identically on `basequal`, `rb10rep`, `rb14rep`:

| probe | `basequal` (auto) | `rb10rep` (10 GiB) | `rb14rep` (14 GiB) |
| --- | --- | --- | --- |
| `q1_fact` | `KV OK` | `KV OK` | `KV OK` |
| `q2_math` | `214.5 km` | `214.5 km` | `214.5 km` |
| `q3_code` | **empty final text** | empty | empty |
| `q4_rust` | complete Rust `fib` (107 ch) | **truncated mid-expression** (83 ch) | complete (107 ch) |
| `q5_prose` | 3 correct sentences (379 ch) | 3 sentences (355 ch) | 3 sentences (352 ch) |
| `q6_sum` | **empty final text** | empty | empty |

- **The resident budget does not degrade answers**: everything that answers, answers the same
  way in all three arms. So the 5.9× prefill win is not paid for in output quality.
- `q3_code` / `q6_sum` return reasoning but **no final text in every arm**, including the
  untouched serving config: a serve-layer or token-budget artifact to chase separately, not a
  config effect. `q4_rust` truncating in exactly one of three arms says the truncation budget
  is marginal on that prompt, so do not read it as a 10 GiB penalty.

## Verdict for this box

1. **Keep `--kv k8v4` and the auto expert cache.** No VRAM change is justified; the sweep
   found nothing above auto worth its risk, and one notch above it is catastrophic.
2. **`--resident-budget-gib 10` is the first change that actually breaks the drive ceiling on
   this box** (144.6 → 24.6 s/32k, 5.9×), it survives replication, and **it costs nothing in
   answer quality** (§3). What it still costs: 10 GiB pinned on a 31.2 GiB box, and the warm
   small-prompt path gets slower (L3 28.8 vs 45.2 tok/s; XL1 decode is a mixed 15.9 vs 9.7).
   Not adopted this round — it is a real trade, not a free flag, and the box's dominant
   pattern is the resend loop, where the warm path (0.2 s read) already beats it. The win is
   for **cold** 128k first turns. `--resident-budget-gib 14` trades the other way
   (32.1 s/32k prefill, 26.8 tok/s XL1 decode).
3. **`q3_code` / `q6_sum` empty answers, root-caused on the live endpoint:** the serve layer
   puts chain-of-thought in `reasoning_content` and the answer in `content`, and reasoning
   counts against `max_tokens`. `max_tokens: 16` on a 58-token prompt returned
   `content: ""` with 16 completion tokens spent on reasoning; the same prompt at
   `max_tokens: 64` returned `content: "BACK UP"`, `reasoning_content` present,
   `finish_reason: stop`. The harness's quality probes ran at a small `max_tokens`, so the
   two "empty" answers are a **token-budget artifact of the probe**, not a model or config
   defect. Any client with a small `max_tokens` on this thinking model will see empty
   answers — that is a real trap for consumers, not just for the harness.

## Harness notes (the round cost 30 idle minutes to a driver bug)

- A chained launcher (`wait10.ps1`) was **never started** — I believed the plan instead of
  the process table. batch9 finished at 22:25 and nothing ran until I checked
  `Win32_Process` command lines at 22:29. Assert the process exists after launching it.
- Local follower scripts die at their own wall-clock cap while the remote batch keeps
  running; "no new output" is evidence about the watcher, not the run.
- `quality.json` is a map keyed by prompt tag (`prompt_tok` / `reasoning_head` / `text` /
  `decode_tok_s`), not an array of rows; a reader that guesses the shape reports "no
  quality output" instead of raising.

## Serving restored (2026-12-01 23:35)

batch11 left three processes behind on the **arm** config (`strata-msi2-rb-base.json`), one of
them holding the 8080 listener — an arm that ends does not necessarily clean the serve layer
up. Killed `server.py` (both the `.venv` and the system-`Python312` copies) and `strata.exe`,
relaunched `terminal\run-iq2_xs.bat`, then verified rather than assumed:

- `192.168.1.3:8080` listening again, served from `strata-iq2_xs.json`.
- Live `strata.exe` command line: exactly one `--kv k8v4`, `--max-context 131072`,
  `--expert-cache auto`, no `--resident-budget-gib`, no `--expert-cache` override.
- `POST /v1/chat/completions` → `content: "BACK UP"`, `finish_reason: stop`,
  58 prompt / 31 completion tokens, 53 cached.

## Follow-up, 2026-12-02 — an on-demand XL profile, not a live-config change

Asked whether `--resident-budget-gib 10` should be added to the serving JSON. Not for this
box's live endpoint, and the numbers say why: MSI2 serves `modelRoles.advisor` (the turn
reviewer) and `smol` — small prompts, warm prefix, single slot, latency-sensitive. That is
exactly the path the flag slows (L3 45.2 → 28.8 tok/s; 128k resend decode 47.0 → 20.7), and
free RAM at rest measured **10.0 GiB of 31.2 GiB**, so a 10 GiB pinned arena has no admission
headroom left. `--resident-budget-gib 14` is ruled out by the same measurement.

What was added instead is a second profile you start when the work is a cold long document,
one at a time on the same endpoint:

- `terminal\strata-iq2_xs-xl10.json` — a copy of the live JSON with
  `user_args = ["--kv","k8v4","--resident-budget-gib","10"]` and `log` moved to
  `strata-iq2_xs-xl10.log`; port stays 8080.
- `terminal\run-iq2_xs-xl10.bat` — same launcher, but it refuses to start while something
  already owns 8080, so it cannot double-load 63.9 GiB of experts into 31.2 GiB of RAM.

Verified rather than assumed: the JSON parses on the box and reports the intended
`user_args` / `log` / `port`; the live JSON's SHA-256 is unchanged (`53B3B091…`); and the
guard, run under real `cmd` semantics with the live serve up, prints the refuse branch. The
profile has **not** been started — its flags are the already-proven `rb10` arm set
(24.6 s/32k, needle correct), so the only new thing is the JSON plumbing.

Two things about the live serve worth recording, both found while doing this:

1. Two `serve\server.py` processes are up (`terminal\.venv` pid 39664 and system
   `Python312` pid 32756) and the 8080 listener is the **system-Python** one. That is the
   same shape flagged as leftovers on 2026-12-01, so it is the launcher's normal shape, not
   a leak — but it means "which python owns the endpoint" cannot be assumed from the `.bat`.
2. The running engine command line carries `--draft dflash2 --draft-model … --spec 6
   --draft-conf 0.8`, none of which appear in the live JSON (`args` there says `--spec 4`,
   `--mtp …`, `--spec-min-p 0.5`). The config JSON is **not** the sole source of the engine
   command line, so it is not the whole truth when comparing arms.
