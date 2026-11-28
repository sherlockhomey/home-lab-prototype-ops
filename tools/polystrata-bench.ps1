param(
  [string]$BaseUrl = 'http://127.0.0.1:8080',
  [int]$Snips = 30,
  [int]$MaxTokens = 128
)
# PolyStrata /v1 benchmark. See polystrata-bench.md for how to read the numbers.
$ErrorActionPreference = 'Continue'
$chat = $BaseUrl.TrimEnd('/') + '/v1/chat/completions'
$hb = @{ model = 'x'; messages = @(@{ role = 'user'; content = 'Say OK' }); max_tokens = 4; temperature = 0 } | ConvertTo-Json -Compress

# wait for the engine rather than failing: a restart plus model load can take minutes
$ready = $false
for ($i = 0; $i -lt 40; $i++) {
  try { $x = Invoke-RestMethod -Uri $chat -Method Post -ContentType 'application/json' -Body $hb -TimeoutSec 120; if ($x.usage) { $ready = $true; break } }
  catch { Start-Sleep -Seconds 10 }
  Start-Sleep -Seconds 5
}
if (-not $ready) { Write-Output 'ENGINE-NOT-READY'; exit 1 }
for ($i = 0; $i -lt 3; $i++) { Invoke-RestMethod -Uri $chat -Method Post -ContentType 'application/json' -Body $hb -TimeoutSec 600 | Out-Null; Start-Sleep -Seconds 2 }

$snips = @(
  'func processBatch(items []Item) error { for i := range items { if err := items[i].Validate(); err != nil { return fmt.Errorf(item %d, err) } } store.Flush(); return nil }',
  'type Route struct { Path string; Handler http.HandlerFunc; Auth bool; Timeout time.Duration; Retries int }',
  'func TestParser(t *testing.T) { cases := []pair; for _, c := range cases { got := Parse(c.in); if got != c.want { t.Fatalf(mismatch) } } }',
  'func (s *Server) shutdown(ctx context.Context) error { s.mu.Lock(); defer s.mu.Unlock(); for _, c := range s.conns { c.Close() } return s.listener.Close() }',
  'var registry = map[string]Factory{}; func Register(name string, f Factory) { if _, dup := registry[name]; dup { panic(duplicate) }; registry[name] = f }'
)
$sb = New-Object System.Text.StringBuilder
[void]$sb.Append('You are a coding assistant. Reference material follows. ')
for ($i = 0; $i -lt $Snips; $i++) { [void]$sb.Append($snips[$i % 5] + ' // block ' + $i + "`n") }
$payload = @{ model = 'x'; messages = @(@{ role = 'user'; content = $sb.ToString() }); max_tokens = $MaxTokens; temperature = 0 } | ConvertTo-Json -Depth 5 -Compress
$p = Join-Path $env:TEMP 'polystrata-bench-payload.json'
[System.IO.File]::WriteAllText($p, $payload)
$arg = '@' + $p

for ($rep = 1; $rep -le 2; $rep++) {
  $t0 = Get-Date
  $j = curl.exe -s -m 1800 -X POST $chat -H 'Content-Type: application/json' --data $arg
  $wall = ((Get-Date) - $t0).TotalSeconds
  $raw = ($j | Out-String)
  $ob = $raw | ConvertFrom-Json
  if ($ob.timings) {
    [pscustomobject]@{
      Rep        = $rep
      PromptTok  = $ob.usage.prompt_tokens
      ReadTokS   = [math]::Round($ob.usage.prompt_tokens / ($ob.timings.prompt_ms / 1000), 1)
      ReadS      = [math]::Round($ob.timings.prompt_ms / 1000, 1)
      DecodeTokS = [math]::Round(1000 / $ob.timings.predicted_per_token_ms, 1)
      GenTok     = $ob.usage.completion_tokens
      WallS      = [math]::Round($wall, 1)
    } | Format-List
  }
  else { Write-Output ('REP' + $rep + ' FAILED: ' + $raw.Substring(0, [math]::Min(200, $raw.Length))) }
}
$os = Get-CimInstance Win32_OperatingSystem
Write-Output ('freeRAM_GB=' + [math]::Round($os.FreePhysicalMemory / 1MB, 1))
$smi = & 'nvidia-smi.exe' --query-gpu=memory.used,temperature.gpu --format=csv,noheader 2>$null
if ($smi) { Write-Output ('gpu=' + ($smi -join ';')) }
