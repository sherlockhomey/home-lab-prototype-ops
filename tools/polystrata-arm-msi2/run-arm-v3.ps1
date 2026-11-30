param(
  [Parameter(Mandatory=$true)][string]$Label,
  [string]$Config = 'C:\Users\Garnell\playground\msi2-arm\strata-msi2-base.json',
  [int]$SettleSeconds = 55,
  [int]$Blocks = 90,
  [int]$XLBlocks = 0,
  [switch]$XlWarm,
  [int]$MaxTokens = 160,
  [switch]$Quality,
  [switch]$OverMax,
  [switch]$NoRestart
)
# MSI2 arm runner. One arm: stop the IQ2_XS serve tree, start it with $Config (detached),
# wait, settle, probe (L = ~5.3k cold then warm, S = short, optional XL = long prompt + needle),
# then dump the engine-log delta and resource snapshot.
$ErrorActionPreference = 'Continue'
$Term = 'C:\Users\Garnell\repos\PolyStrata\terminal'
$Log  = Join-Path $Term 'strata-iq2_xs.log'
$Out  = Join-Path 'C:\Users\Garnell\playground\msi2-arm' ('arm-' + $Label)
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$LogMark = 0
if (Test-Path $Log) { $LogMark = (Get-Item $Log).Length }
$chat = 'http://192.168.1.3:8080/v1/chat/completions'
$py   = Join-Path $Term '.venv\Scripts\python.exe'
$script:results = @()

$tmpl = @(
  'func processBatch%d(items []Item) error { for i := range items { if err := items[i].Validate(); err != nil { return fmt.Errorf("item %%d: %%w", i, err) } } return store.Flush() }',
  'type Route%d struct { Path string; Handler http.HandlerFunc; Auth bool; Timeout time.Duration; Retries int; Owner string }',
  'func TestParser%d(t *testing.T) { cases := []pair{ {"in", "out"} }; for _, c := range cases { got := Parse(c.in); if got != c.want { t.Fatalf("mismatch for %%s", c.in) } } }',
  'func (s *Server) shutdown%d(ctx context.Context) error { s.mu.Lock(); defer s.mu.Unlock(); for _, c := range s.conns { c.Close() } return s.listener.Close() }',
  'var registry%d = map[string]Factory{}; func Register%d(name string, f Factory) { if _, dup := registry%d[name]; dup { panic("duplicate " + name) }; registry%d[name] = f }'
)
function Get-RefMaterial([int]$N) {
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.AppendLine('You are a coding assistant. Reference material follows, then a question at the end.')
  for ($i = 0; $i -lt $N; $i++) {
    $t = $tmpl[$i % 5]
    [void]$sb.AppendLine(($t -replace '%d', $i) + ' // block-' + $i + ' id=' + (60000 + $i * 7))
  }
  return $sb.ToString()
}
function Post-Prompt([string]$Content, [int]$MaxTok, [string]$FileTag) {
  $payload = @{ model = 'x'; messages = @(@{ role = 'user'; content = $Content }); max_tokens = $MaxTok; temperature = 0 } | ConvertTo-Json -Depth 5 -Compress
  $p = Join-Path $Out ($FileTag + '.json')
  [System.IO.File]::WriteAllText($p, $payload)
  $t0 = Get-Date
  $j = curl.exe -s -m 5400 -X POST $chat -H 'Content-Type: application/json' --data ('@' + $p)
  $wall = ((Get-Date) - $t0).TotalSeconds
  return @{ json = ($j | Out-String); wall = $wall }
}
function Record([string]$Tag, $r) {
  $ob = $r.json | ConvertFrom-Json
  if (-not $ob.timings) {
    $msg = (($r.json -replace '\s+',' ')); if ($msg.Length -gt 300) { $msg = $msg.Substring(0,300) }
    Write-Output ($Tag + ' FAILED: ' + $msg); return $null
  }
  $row = [pscustomobject]@{
    Arm = $Label; Tag = $Tag
    PromptTok  = $ob.usage.prompt_tokens
    CachedTok  = $ob.usage.prompt_tokens_details.cached_tokens
    ReadTokS   = [math]::Round($ob.timings.prompt_per_second, 1)
    ReadS      = [math]::Round($ob.timings.prompt_ms / 1000, 1)
    DecodeTokS = [math]::Round($ob.timings.predicted_per_second, 1)
    GenTok     = $ob.usage.completion_tokens
    DraftN     = $ob.timings.draft_n
    DraftAcc   = $ob.timings.draft_n_accepted
    WallS      = [math]::Round($r.wall, 1)
  }
  $script:results += $row
  Write-Output ($row | ConvertTo-Json -Compress)
  return $ob
}

# ---- stop the serve tree (children first, so nothing respawns) --------
if (-not $NoRestart) {
  for ($pass = 0; $pass -lt 6; $pass++) {
    # any serve layer answering on 8080, whatever config file it was started with
    $targets = Get-CimInstance Win32_Process | Where-Object {
      ($_.Name -in 'strata.exe','strata-vision.exe') -or
      ($_.Name -eq 'python.exe' -and $_.CommandLine -match 'server\.py') -or
      ($_.Name -eq 'cmd.exe' -and $_.CommandLine -match 'run-iq2_xs')
    }
    if (-not $targets) { break }
    # top-down so the serve layer cannot respawn the engine behind us
    foreach ($p in ($targets | Where-Object { $_.Name -eq 'cmd.exe' }))               { Write-Output ('kill ' + $p.ProcessId + ' cmd');     Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    foreach ($p in ($targets | Where-Object { $_.Name -eq 'python.exe' -and $_.ExecutablePath -like '*\.venv\*' }))    { Write-Output ('kill ' + $p.ProcessId + ' py-server'); Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    foreach ($p in ($targets | Where-Object { $_.Name -eq 'python.exe' -and $_.ExecutablePath -notlike '*\.venv\*' })) { Write-Output ('kill ' + $p.ProcessId + ' py-child'); Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    foreach ($p in ($targets | Where-Object { $_.Name -in 'strata.exe','strata-vision.exe' })) { Write-Output ('kill ' + $p.ProcessId + ' ' + $p.Name); Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 4
  }
  # engine gone? VRAM should drop back, and nothing may still hold port 8080
  for ($i = 0; $i -lt 20; $i++) {
    if (-not (Get-Process -Name strata -ErrorAction SilentlyContinue)) { break }
    Start-Sleep -Seconds 3
  }
  if (Get-Process -Name strata -ErrorAction SilentlyContinue) { Write-Output 'ARM-ABORT: strata.exe survived the stop'; $script:abort = 1 }
  $holder = @()
  $os0 = Get-CimInstance Win32_OperatingSystem
  Write-Output ('after stop: freeRAM_GB=' + [math]::Round($os0.FreePhysicalMemory/1MB,1) + ' gpu=' + ((& 'nvidia-smi.exe' --query-gpu=memory.used --format=csv,noheader) -join ''))

  # ---- start detached with this arm's config --------------------------
  Start-Process -FilePath $py -ArgumentList @((Join-Path $Term 'serve\server.py'),'--engine','strata','--config',"`"$Config`"",'--host','192.168.1.3','--port','8080') -WorkingDirectory $Term -WindowStyle Hidden
  Write-Output ('engine -> ' + $Config)
  $wantArgs = (Get-Content $Config -Raw | ConvertFrom-Json).args -join ' '
  Set-Content -Path (Join-Path $Out 'args.txt') -Value $wantArgs
  Write-Output ('want args: ' + $wantArgs)

  # guard: the engine that answers MUST carry this arm's flags. A surviving old serve layer
  # respawns the engine with its own args and would silently make every arm a base repeat.
  $observed = ''
  for ($i = 0; $i -lt 40; $i++) {
    $cl = (Get-CimInstance Win32_Process -Filter "Name='strata.exe'").CommandLine
    if ($cl) { $observed = ($cl -replace '^.*strata\.exe\s+',''); break }
    Start-Sleep -Seconds 3
  }
  if (-not $observed) { Write-Output 'ARM-ABORT: no strata.exe came up'; $script:abort = 1 }
  $servers = @(Get-CimInstance Win32_Process -Filter "Name='python.exe'" | Where-Object { $_.CommandLine -match 'server\.py' -and $_.ExecutablePath -like '*\.venv\*' })
  if ($servers.Count -ne 1) { Write-Output ('ARM-ABORT: ' + $servers.Count + ' venv serve layers alive (want 1)'); $script:abort = 1 }
  $wantTokens = (($wantArgs -split '\s+') | Where-Object { $_ -like '--*' } | Select-Object -Unique)
  $missing = @($wantTokens | Where-Object { $observed -notmatch [regex]::Escape($_) })
  # --max-context is a hard requirement; other value flags may be adjusted by the serve layer's
  # vram_fit, so read what it landed on and report it instead of aborting.
  $ctx = [regex]::Match($observed,'--max-context\s+(\d+)')
  $notes = @()
  $wt = $wantArgs -split '\s+'
  for ($k = 0; $k -lt $wt.Count; $k++) {
    if ($wt[$k] -like '--*' -and $wt[$k+1] -and $wt[$k+1] -notlike '--*') {
      $m = [regex]::Match($observed, [regex]::Escape($wt[$k]) + '\s+(\S+)')
      if ($m.Success -and $m.Groups[1].Value -ne $wt[$k+1]) { $notes += ($wt[$k] + ' asked ' + $wt[$k+1] + ' got ' + $m.Groups[1].Value) }
    }
  }
  if ($missing) {
    Write-Output ('ARM-ABORT ARGS-MISMATCH missing=' + ($missing -join ','))
    Write-Output ('observed: ' + $observed)
    $script:abort = 1
  }
  if (-not $ctx -or [int]$ctx.Groups[1].Value -ne 131072) {
    Write-Output ('ARM-ABORT CONTEXT: ' + $(if ($ctx) { $ctx.Groups[1].Value } else { 'none' }))
    $script:abort = 1
  }
  if ($notes) { Write-Output ('serve-layer adjustments: ' + ($notes -join '; ')) }
  Write-Output ('args verified on live engine; ctx=' + $ctx.Groups[1].Value + ' (' + $servers.Count + ' serve layer)')

  $hb = @{ model = 'x'; messages = @(@{ role = 'user'; content = 'Say OK' }); max_tokens = 4; temperature = 0 } | ConvertTo-Json -Compress
  $ready = $false
  for ($i = 0; $i -lt 40; $i++) {
    try { $x = Invoke-RestMethod -Uri $chat -Method Post -ContentType 'application/json' -Body $hb -TimeoutSec 180; if ($x.usage) { $ready = $true; break } }
    catch { Start-Sleep -Seconds 10 }
    Start-Sleep -Seconds 5
  }
  if (-not $ready) { Write-Output 'ENGINE-NOT-READY'; exit 1 }
  Write-Output ('ready; settling ' + $SettleSeconds + 's')
  Start-Sleep -Seconds $SettleSeconds
} else {
  Write-Output 'no-restart probe'
}

# ---- probes ----------------------------------------------------------
if ($script:abort) {
  Write-Output 'ARM-SKIPPED: guard failed, probes not run (see ARM-ABORT lines above)'
  Set-Content -Path (Join-Path $Out 'ABORTED.txt') -Value 'guard failed'
  return
}
$refL = Get-RefMaterial $Blocks
# L1 cold read, L2 same prompt (checkpoint reuse), L3 identical again a minute later
# (this is the one the conversation-cache parking decides), L4 a different ~5k prompt.
for ($rep = 1; $rep -le 3; $rep++) {
  $null = Record ('L' + $rep) (Post-Prompt $refL $MaxTokens ('payload-L' + $rep))
  if ($rep -lt 3) { Start-Sleep -Seconds 60 }
}
$refL2 = (Get-RefMaterial $Blocks) -replace 'id=60000', 'id=91000'
$null = Record 'Lfresh' (Post-Prompt ($refL2 -replace 'func processBatch0', 'func processBatchQ7') $MaxTokens 'payload-Lfresh')

$short = 'Explain in plain language what a KV cache is in a transformer decoder, and why quantising it saves memory. Be concise.'
$null = Record 'S' (Post-Prompt $short $MaxTokens 'payload-S')

if ($XLBlocks -gt 0) {
  # context verification, three ways: near-max accepted, needle at depth correct, >max refused
  $refXL = Get-RefMaterial $XLBlocks
  $needleAt = [int]($XLBlocks * 0.55)
  $refXL = $refXL -replace ('// block-' + $needleAt + ' '), ('LANTERN 4711 // block-' + $needleAt + ' ')
  $q = 'Below is reference material that contains exactly one line with the word LANTERN. Reply with only the 4-digit number that follows it. Reference material follows. ' + $refXL + ' END OF MATERIAL. Answer now.'
  $ob = Record 'XL1' (Post-Prompt $q 300 'payload-XL1')
  $ans = ''
  if ($ob -and $ob.choices) { $ans = (([string]$ob.choices[0].message.content) -replace '\s+',' ') }
  Write-Output ('NEEDLE: ' + $ans)
  Set-Content -Path (Join-Path $Out 'needle.txt') -Value $ans
  if ($XlWarm) { $null = Record 'XL2' (Post-Prompt $q 120 'payload-XL2') }
  if (-not $OverMax) { Write-Output 'OVER132k check skipped (arm does not touch context flags)' }
  else {
  $over = Get-RefMaterial 2200
  $op = Join-Path $Out 'payload-OVER.json'
  [System.IO.File]::WriteAllText($op, (@{ model = 'x'; messages = @(@{ role = 'user'; content = ('Question: which word is unusual here? ' + $over) }); max_tokens = 40; temperature = 0 } | ConvertTo-Json -Depth 5 -Compress))
  $t0 = Get-Date
  $raw = (curl.exe -s -m 5400 -X POST $chat -H 'Content-Type: application/json' --data ('@' + $op)) | Out-String
  $wallOver = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
  $ov = $null; try { $ov = $raw | ConvertFrom-Json } catch {}
  if ($ov -and $ov.usage) {
    Write-Output ('OVER132k ACCEPTED (bad): prompt_tokens=' + $ov.usage.prompt_tokens + ' wall=' + $wallOver + 's')
  } else {
    $em = ($raw -replace '\s+',' ')
    if ($em.Length -gt 220) { $em = $em.Substring(0,220) }
    Write-Output ('OVER132k refused (good) after ' + $wallOver + 's: ' + $em)
  }
  }
}

$script:results | ConvertTo-Json | Set-Content -Path (Join-Path $Out 'bench.json')

if ($Quality) {
  $qprompts = @(
    @{ n='q1_fact';  q='Reply with exactly: KV OK' },
    @{ n='q2_math';  q='A train leaves at 14:20 travelling 78 km/h. How far has it gone by 17:05? Answer with the number and km.' },
    @{ n='q3_code';  q='In Go, write a function that returns the indices of two numbers in a slice that add up to a target. Return only code.' },
    @{ n='q4_rust';  q='Convert this Python to Rust, output only the Rust code: def fib(n): return n if n < 2 else fib(n-1)+fib(n-2)' },
    @{ n='q5_prose'; q='Summarise in three sentences what a race condition is and how a mutex prevents it.' },
    @{ n='q6_sum';   q=('In two sentences, what is the main risk in this Go code? ' + (Get-RefMaterial 40)) }
  )
  $qout = [ordered]@{}
  foreach ($q in $qprompts) {
    $r = Post-Prompt $q.q 300 ('q-' + $q.n)
    $ob = $r.json | ConvertFrom-Json
    $txt = ''; $rsn = ''
    if ($ob.choices) { $txt = [string]$ob.choices[0].message.content; $rsn = [string]$ob.choices[0].message.reasoning_content }
    $qout[$q.n] = @{ text = $txt; reasoning_head = $rsn.Substring(0, [math]::Min(220, $rsn.Length)); prompt_tok = $ob.usage.prompt_tokens; decode_tok_s = $(if ($ob.timings) { [math]::Round($ob.timings.predicted_per_second, 1) } else { $null }) }
    $flat = (($rsn + ' || ' + $txt) -replace '\s+', ' ')
    if ($flat.Length -gt 190) { $flat = $flat.Substring(0, 190) }
    Write-Output ('quality ' + $q.n + ': ' + $flat)
  }
  $qout | ConvertTo-Json -Depth 5 | Set-Content -Path (Join-Path $Out 'quality.json')
}

# ---- engine-log delta + resources ------------------------------------
$fs = [System.IO.File]::Open($Log, 'Open', 'Read', 'ReadWrite')
[void]$fs.Seek($LogMark, [System.IO.SeekOrigin]::Begin)
$sr = New-Object System.IO.StreamReader($fs)
$tail = $sr.ReadToEnd()
$sr.Close(); $fs.Close()
Set-Content -Path (Join-Path $Out 'engine-log.txt') -Value $tail
$os = Get-CimInstance Win32_OperatingSystem
Write-Output ('freeRAM_GB=' + [math]::Round($os.FreePhysicalMemory / 1MB, 1))
Write-Output ('gpu=' + ((& 'nvidia-smi.exe' --query-gpu=memory.used,memory.total,temperature.gpu,power.draw --format=csv,noheader) -join ';'))
Write-Output ('OUT=' + $Out)
