# Homelab Topology — draft v1

Drawn from the live inventory (`configs/inventory.yaml`, 2026-11-26) plus the role
decisions made on 2026-11-27. **Draft on purpose**: settled parts are solid lines,
undecided parts are dashed.

## Settled so far

- CRS is the **gateway + embeddings** node. Single OpenAI-compatible address that
  clients call; it decides local-vs-cloud and which model answers.
- The **embedding index lives on CRS** (embeddinggemma-2-Q8, 0.3 GB).
- **Jenkins returns to CRS** later, making CRS the always-on control node.
- **Antigravity/Gemini stays interactive on MSI** for now; not on ENG-LLM3.
- **ENG-LLM3 is a time-boxed test.** Nothing permanent lands on it until its real
  power cost is measured.

## Data / inference plane

```mermaid
flowchart TD
    subgraph YOU["Your clients"]
        OMP["Oh My Pi (main TUI)"]
        LIN["Linger"]
        IDE["IDE / Antigravity"]
    end

    subgraph CRS["CRS · 192.168.1.6 · GATEWAY"]
        GW["llama.cpp shim: route by model class,<br/>budget + fallback logging"]
        EMB["embeddinggemma-2 Q8<br/>+ embedding index"]
        FAST["gemma-4-E2B (2.9GB)<br/>fast / cheap chat"]
        REPO["model repository<br/>1.4 TB free"]
        JEN["Jenkins (planned)"]
    end

    subgraph LLM3["ENG-LLM3 'jupiter' · 192.168.1.10 · test"]
        BIG["Qwen3.8 IQ3_S 78GB (Strata)<br/>8x A16 slices x 16GB"]
        SLICE["slice allocation<br/>one board enough?"]
    end

    subgraph EDGE["Client-class nodes (PolyStrata)"]
        MSI["MSI · .4<br/>RTX 2070 8GB<br/>Tiel-Coder-35B-A3B"]
        MSI2["MSI2 · .3<br/>5070 Ti 12GB<br/>Qwen3.8 IQ2_XS 63GB"]
        CLEVO["CLEVO · .5<br/>T1000 8GB<br/>Inkling-2-Mini"]
    end

    DS["DeepSeek API<br/>$20 credit pool"]
    GM["Gemini (Google, paid)"]

    OMP --> GW
    LIN --> GW
    GW --> FAST
    GW --> EMB
    GW --> BIG
    GW --> MSI2
    GW --> CLEVO
    GW -.-> DS
    IDE --> GM
    MSI2 -. "weights pulled from" .-> REPO
    CLEVO -. "weights pulled from" .-> REPO
    BIG -. "weights pulled from" .-> REPO
    BIG -. SLICE
    JEN -.-> GW
```

ASCII fallback, same shape:

```
  Oh My Pi ┐                         ☁ DeepSeek ($20 pool)
  Linger   ├──► CRS  :8080  ─────────┘        (gateway owns the key)
  other    ┘        │
                    ├── gemma-4-E2B 2.9GB   fast/cheap chat
                    ├── embeddinggemma-2 Q8 + index   (0.3GB)
                    ├── model repo, 1.4TB free  ← other nodes pull weights
                    ├── Jenkins (planned)
                    │
                    ├──► ENG-LLM3 192.168.1.10   Qwen3.8 IQ3_S 78GB
                    │      8x A16 x 16GB, 191GB RAM   [test node, costed]
                    │      ┈┈ slice split undecided, maybe 1 board
                    ├──► MSI2  192.168.1.3   5070 Ti 12GB   ⚠ on Wi-Fi 7, 2.5GbE idle
                    └──► CLEVO 192.168.1.5   T1000 8GB

  MSI (192.168.1.4) = your seat: Antigravity/Gemini, TUIs, plus its own
  Tiel-Coder-35B-A3B at :8080.  Cloud keys live in exactly two places:
  DeepSeek at the gateway, Gemini in your MSI login.
```

## Management / power plane (the Redfish project)

Nothing here works yet — this is the target, and step one is physical.

```mermaid
flowchart LR
    subgraph OOB["Out-of-band management network (does not exist yet)"]
        L3B["ENG-LLM3 BMC<br/>iBMC / AST2500<br/>X11SPG-TF"]
        SW["management switch or<br/>direct point-to-point"]
    end
    subgraph CRS2["CRS · collector host"]
        COL["Redfish poller<br/>health + power sensors"]
        TSDB["time-series store<br/>(InfluxDB / Prometheus)"]
        DASH["Grafana: kWh and $/month<br/>per device"]
    end
    L3B --- SW --- COL
    COL --> TSDB --> DASH
    TSDB -. "IPMI fallback for<br/>Redfish-poor X11 firmware" .-> COL
```

Blocker, verified 2026-11-27: no Redfish listener answers anywhere on
192.168.1.x. Supermicro's BMC lives on its own **dedicated management port** —
until that port is cabled and addressed, there is nothing to poll. Also worth
knowing before writing a collector: X11-generation iBMC firmware may need the
ODP plugin for full sensor exposure, and newer Redfish schemas move power under
`PowerSubsystem` / `EnvironmentMetrics` rather than the chassis `Power` resource.
IPMI over `ipmitool` is the pragmatic fallback for getting a watt reading early.

Non-BMC devices still need a plan: MSI, MSI2 and CLEVO are laptops/desktops with
no BMC, so their draw comes from OS-side telemetry (`nvidia-smi` power.draw, CPU
package power) or a metered PDU/smart plug.

## Measured idle GPU draw (nvidia-smi, 2026-11-27)

| Node | GPU | Idle draw | Cap |
|---|---|---|---|
| MSI | RTX 2070 8GB | 11.0 W (18% util) | not reported |
| MSI2 | RTX 5070 Ti Laptop 12GB | 7.9 W | not reported |
| CLEVO | T1000 8GB | not reported | 50 W |
| CRS | T1000 8GB | not reported | 50 W |
| ENG-LLM3 | 8x A16 16GB | 12.7–18.7 W per slice | **62.5 W per slice** (500 W both boards) |

Whole-box estimate for ENG-LLM3: **150–250 W continuous**, which is both a
line-item cost and a heat load inside the house. That number is the reason it
stays a test node.

## Still open

1. A16 slice allocation on ENG-LLM3 — how many slices per use case, and whether
   one board can be retired outright.
2. Wiring: CRS is the weak link at 432 Mbps USB Wi-Fi while holding the weights
   repo; MSI2 has an idle 2.5 GbE port. A 2.5 GbE switch fixes both.
3. Whether the Redfish collector polls only BMC-equipped gear first (just
   ENG-LLM3) or waits for a PDU that covers everything.
4. Fine-tuning target: MSI2 is the only realistic QLoRA box (12 GB, 32 GB RAM).
