# MSI GP65 Leopard

## 🖥️ Machine Profile 
* **Role:** Primary Logic Hub / SDET Development Node.
* **Environment:** Windows 11 (Native Development).
* **Primary Duty:** Drafting architectural blueprints, framework scaffolding, and defining the "Contract" between the UI and Automation layers.

---

## 🏗️ Project: Agentic QA Sandbox (Initialization)
This machine serves as the "Master Blueprint" station. It is where we verify code integrity locally before shipping logic to the **Legion Pro 7 (Action Hub)** for heavy-duty pipeline execution.

### 🛠️ The Technical Stack
| Component | Technology | Role |
| :--- | :--- | :--- |
| **Frontend** | Next.js 15 (App Router) | The target "Sandbox" application. |
| **Automation** | Playwright (TS) | The robot engine designed for POM-based testing. |
| **Logic Pattern** | Page Object Model (POM) | Decoupling element locators from test scripts. |
| **Sync Bridge** | TortoiseGit | GUI-based management for the GitHub "Source of Truth." |
| **Locator Strategy** | data-testid | Professional standard for stable, contract-based testing. |

---

## 📈 Milestone Log & Learning Points

### ✅ Phase 1: Infrastructure Scaffolding ("The Crawl")
* **Concurrent Scaffolding:** Initialized `next-js-app` and `playwright-framework` in isolated directories to prevent "Zombie Code" dependency bleeding.
* **Clean Slate Protocol:** Enforced strict `.gitignore` hygiene to ensure multi-gigabyte `node_modules` and `.next` caches are never pushed to the cloud.

### ✅ Phase 2: POM Integration ("The Walk")
* **Relative Pathing Logic:** Successfully moved from "Hardcoded GPS" (Absolute URLs) to "Environment Agnostic" testing. By setting a `baseURL` in the config, the code became portable between the MSI and the Legion.
* **Stable Locator Contract:** Implemented `data-testid`. Proved that the automation suite survives UI refactoring (e.g., changing button IDs) without failing, as long as the test ID remains constant.

### ✅ Phase 3: Repository Isolation ("The Polyrepo Pivot")
* **Surgical Extraction:** Organized the MSI workspace into a Polyrepo structure. Created the `agentic-qa-sandbox` folder to house the specific project Monorepo sit side-by-side with the pre-existing Ops and Skeleton repos.
* **The GitHub Bridge:** Successfully initialized the Git state via TortoiseGit and pushed the baseline to the "Action Hub" (GitHub) for Jenkins consumption.

---

## 🔌 Connectivity Map
`[MSI GP65 (Logic Hub)] -> [GitHub (The Source)] -> [Legion Pro 7 (Action Hub / Jenkins)]`

---

## ⚠️ Troubleshooting "Cheat Sheet"
* **Working Directory Errors:** Always ensure the terminal is at the "Root" of the specific project (where `package.json` lives) before running `npm` commands.
* **TortoiseGit Overlay Icons:** * **Green Check:** Logic is in sync with the cloud.
    * **Red Exclamation:** Local logic has drifted (Commit required).

---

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

## Known headroom before measuring

MSI's flag set is bare compared with MSI2's. MSI loads an MTP draft model file but
passes **no** `--draft` / `--spec` / `--draft-model` flags, so speculative decoding
never runs. MSI2 already uses dflash2 draft + int8 KV + mmap-experts + spec decode.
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
