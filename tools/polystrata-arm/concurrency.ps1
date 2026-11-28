# Slot test: 1 request at a time vs 2 at once, on the config the engine is already running.
# Engine logs per-request timings, so we only have to fire the pair together.
param([int]$Blocks = 90, [int]$MaxTok = 160)
$ErrorActionPreference = 'Continue'
$chat = 'http://127.0.0.1:8080/v1/chat/completions'
$Out  = $PSScriptRoot
$tmpl = @(
  'func processBatch%d(items []Item) error { for i := range items { if err := items[i].Validate(); err != nil { return fmt.Errorf("item %%d: %%w", i, err) } } return store.Flush() }',
  'type Route%d struct { Path string; Handler http.HandlerFunc; Auth bool; Timeout time.Duration; Retries int; Owner string }',
  'func TestParser%d(t *testing.T) { cases := []pair{ {"in", "out"} }; for _, c := range cases { got := Parse(c.in); if got != c.want { t.Fatalf("mismatch for %%s", c.in) } } }',
  'func (s *Server) shutdown%d(ctx context.Context) error { s.mu.Lock(); defer s.mu.Unlock(); for _, c := range s.conns { c.Close() } return s.listener.Close() }',
  'var registry%d = map[string]Factory{}; func Register%d(name string, f Factory) { if _, dup := registry%d[name]; dup { panic("duplicate " + name) }; registry%d[name] = f }'
)
function Get-RefMaterial([int]$N, [int]$Seed) {
  $sb = New-Object System.Text.StringBuilder
  [void]$sb.AppendLine('You are a coding assistant. Reference material follows, then a question at the end. Variant ' + $Seed)
  for ($i = 0; $i -lt $N; $i++) {
    $t = $tmpl[($i + $Seed) % 5]
    [void]$sb.AppendLine(($t -replace '%d', ($i + $Seed * 100)) + ' // block-' + $i + ' id=' + (70000 + $Seed * 1000 + $i * 7))
  }
  return $sb.ToString()
}
function Write-Payload([string]$Content, [int]$MaxTok, [string]$Tag) {
  $p = Join-Path $Out ('slot-' + $Tag + '.json')
  [System.IO.File]::WriteAllText($p, (@{ model='x'; messages=@(@{role='user';content=$Content}); max_tokens=$MaxTok; temperature=0 } | ConvertTo-Json -Depth 5 -Compress))
  return $p
}
function Fire([string]$PayloadPath, [string]$Tag) {
  $o = Join-Path $Out ('slot-out-' + $Tag + '.json')
  $t0 = Get-Date
  $p = Start-Process -FilePath 'curl.exe' -ArgumentList @('-s','-m','3000','-X','POST',$chat,'-H','Content-Type: application/json','--data',('@' + $PayloadPath)) -NoNewWindow -PassThru -RedirectStandardOutput $o
  return @{ proc = $p; t0 = $t0; tag = $Tag; out = $o }
}
function Collect($f) {
  $f.proc.WaitForExit()
  $wall = [math]::Round(((Get-Date) - $f.t0).TotalSeconds, 1)
  $j = Get-Content $f.out -Raw
  $ob = $null; try { $ob = $j | ConvertFrom-Json } catch {}
  $row = [pscustomobject]@{ Tag = $f.tag; WallS = $wall
    PromptTok = $ob.usage.prompt_tokens; Cached = $ob.usage.prompt_tokens_details.cached_tokens
    ReadTokS = [math]::Round($ob.timings.prompt_per_second,1); DecodeTokS = [math]::Round($ob.timings.predicted_per_second,1)
    GenTok = $ob.usage.completion_tokens }
  Write-Output ($row | ConvertTo-Json -Compress)
}

Write-Output '=== A: one request at a time (cold, then cold) ==='
foreach ($s in 1..2) {
  $pa = Write-Payload (Get-RefMaterial $Blocks (30 + $s)) $MaxTok ('a' + $s)
  $f = Fire $pa ('single-' + $s); Collect $f; Start-Sleep -Seconds 4
}
Write-Output '=== B: two requests fired together (both cold) ==='
$pa = Write-Payload (Get-RefMaterial $Blocks 41) $MaxTok 'b1'
$pb = Write-Payload (Get-RefMaterial $Blocks 42) $MaxTok 'b2'
$f1 = Fire $pa 'pair-1'; $f2 = Fire $pb 'pair-2'
Collect $f1; Collect $f2
Write-Output '=== C: two requests fired together (both warm again) ==='
$f1 = Fire $pa 'pair-1w'; $f2 = Fire $pb 'pair-2w'
Collect $f1; Collect $f2
Write-Output 'SLOT-TEST-DONE'
