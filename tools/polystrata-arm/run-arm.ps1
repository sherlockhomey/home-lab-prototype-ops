param(
  [Parameter(Mandatory=$true)][string]$Label,
  [string]$Config = 'C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-ud-q4_k_xl.json',
  [int]$SettleSeconds = 55,
  [int]$Blocks = 90,
  [int]$XLBlocks = 0,
  [switch]$XlWarm,
  [int]$MaxTokens = 160,
  [switch]$Quality
)
# One tuning arm: stop the engine, start it with $Config (detached), wait, settle,
# benchmark (L = ~5.5k cold/warm, S = short, optional XL = long context + needle),
# optional fixed quality prompts, then dump the engine-log delta.
$ErrorActionPreference = 'Continue'
$Term = 'C:\Users\Garnell\repos\PolyStrata\terminal'
$Log  = Join-Path $Term 'strata-tiel-ud-q4_k_xl.log'
$Out  = Join-Path $PSScriptRoot ('arm-' + $Label)
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$LogMark = (Get-Item $Log).Length
$chat = 'http://127.0.0.1:8080/v1/chat/completions'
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
  $j = curl.exe -s -m 3000 -X POST $chat -H 'Content-Type: application/json' --data ('@' + $p)
  $wall = ((Get-Date) - $t0).TotalSeconds
  return @{ json = ($j | Out-String); wall = $wall }
}

function Record([string]$Tag, $r) {
  $ob = $r.json | ConvertFrom-Json
  if (-not $ob.timings) { Write-Output ($Tag + ' FAILED: ' + (($r.json -replace '\s+',' ').Substring(0, [math]::Min(300, $r.json.Length)))); return $null }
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
  Write-Output (($row | ConvertTo-Json -Compress))
  return $ob
}

# ---- stop, then start detached (new console, no inherited pipes) ------
$procs = Get-CimInstance Win32_Process -Filter "Name='python.exe' OR Name='strata-poly.exe'" |
  Where-Object { $_.CommandLine -like '*strata-tiel*' -or $_.Name -eq 'strata-poly.exe' }
foreach ($p in $procs) { Write-Output ("kill " + $p.ProcessId + " " + $p.Name); Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 4

$py = Join-Path $Term '.venv\Scripts\python.exe'
Start-Process -FilePath $py -ArgumentList @('"C:\Users\Garnell\repos\PolyStrata\terminal\serve\server.py"','--engine','strata','--config',"`"$Config`"",'--host','0.0.0.0','--port','8080') -WorkingDirectory 'C:\Users\Garnell\repos\PolyStrata' -WindowStyle Hidden
Write-Output ("engine -> " + $Config)

# ---- wait for readiness ----------------------------------------------
$hb = @{ model = 'x'; messages = @(@{ role = 'user'; content = 'Say OK' }); max_tokens = 4; temperature = 0 } | ConvertTo-Json -Compress
$ready = $false
for ($i = 0; $i -lt 40; $i++) {
  try { $x = Invoke-RestMethod -Uri $chat -Method Post -ContentType 'application/json' -Body $hb -TimeoutSec 120; if ($x.usage) { $ready = $true; break } }
  catch { Start-Sleep -Seconds 10 }
  Start-Sleep -Seconds 5
}
if (-not $ready) { Write-Output 'ENGINE-NOT-READY'; exit 1 }
Write-Output ("ready; settling " + $SettleSeconds + "s")
Start-Sleep -Seconds $SettleSeconds

# ---- probes ----------------------------------------------------------
$refL = Get-RefMaterial $Blocks
for ($rep = 1; $rep -le 2; $rep++) { $null = Record ('L' + $rep) (Post-Prompt $refL $MaxTokens ('payload-L' + $rep)) }

$short = 'Explain in plain language what a KV cache is in a transformer decoder, and why quantising it saves memory. Be concise.'
$null = Record 'S' (Post-Prompt $short $MaxTokens 'payload-S')

if ($XLBlocks -gt 0) {
  $refXL = Get-RefMaterial $XLBlocks
  $needleAt = [int]($XLBlocks * 0.55)
  $refXL = $refXL -replace ('// block-' + $needleAt + ' '), ('LANTERN 4711 // block-' + $needleAt + ' ')
  $q = 'Below is reference material that contains exactly one line with the word LANTERN. Reply with only the 4-digit number that follows it. Reference material follows. ' + $refXL + ' END OF MATERIAL. Answer now.'
  $ob = Record 'XL1' (Post-Prompt $q 300 'payload-XL1')
  $ans = ''
  if ($ob -and $ob.choices) { $ans = (([string]$ob.choices[0].message.content) -replace '\s+',' ') }
  Write-Output ('NEEDLE: ' + $ans)
  Set-Content -Path (Join-Path $Out 'needle.txt') -Value $ans
  if ($XlWarm) { $null = Record 'XL2' (Post-Prompt $q 120 'payload-XL2') } else { $null = Record 'XLshort' (Post-Prompt ('In one short sentence, what does func processBatch0 do? ' + (Get-RefMaterial 6)) 80 'payload-XLshort') }
}

$script:results | ConvertTo-Json | Set-Content -Path (Join-Path $Out 'bench.json')

# ---- fixed quality prompts (greedy) ----------------------------------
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
Write-Output ('gpu=' + ((& 'nvidia-smi.exe' --query-gpu=memory.used,memory.total,temperature.gpu --format=csv,noheader) -join ';'))
Write-Output '--- engine log (arm) ---'
Write-Output $tail
Write-Output ('OUT=' + $Out)
