# Max-context probe with VRAM sampling: one ~128k-token prompt, new content, engine already running.
param([int]$Blocks = 2050, [int]$MaxTok = 300, [int]$Seed = 7)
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
$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('You are a coding assistant. Reference material follows, then a question at the end. Variant ' + $Seed)
for ($i = 0; $i -lt $Blocks; $i++) {
  $t = $tmpl[($i + $Seed) % 5]
  [void]$sb.AppendLine(($t -replace '%d', ($i + $Seed * 1000)) + ' // block-' + $i + ' id=' + (60000 + $Seed * 10000 + $i * 7))
}
$ref = $sb.ToString()
$needleAt = [int]($Blocks * 0.35)
$ref = $ref -replace ('// block-' + $needleAt + ' '), ('LANTERN 6042 // block-' + $needleAt + ' ')
$q = 'Below is reference material that contains exactly one line with the word LANTERN. Reply with only the 4-digit number that follows it. Reference material follows. ' + $ref + ' END OF MATERIAL. Answer now.'
$p = Join-Path $Out ('maxctx2-' + $Seed + '.json')
[System.IO.File]::WriteAllText($p, (@{ model='x'; messages=@(@{role='user';content=$q}); max_tokens=$MaxTok; temperature=0 } | ConvertTo-Json -Depth 5 -Compress))
$o = Join-Path $Out ('maxctx2-out-' + $Seed + '.json')
$mark = (Get-Item 'C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-ud-q4_k_xl.log').Length
$t0 = Get-Date
$proc = Start-Process -FilePath 'curl.exe' -ArgumentList @('-s','-m','3000','-X','POST',$chat,'-H','Content-Type: application/json','--data',('@' + $p)) -NoNewWindow -PassThru -RedirectStandardOutput $o
$samples = @()
while (-not $proc.HasExited) {
  $q2 = & 'nvidia-smi.exe' --query-gpu=memory.used,utilization.gpu --format=csv,noheader,nounits
  $os = Get-CimInstance Win32_OperatingSystem
  $samples += ,@([int]($q2 -split ',')[0], [math]::Round($os.FreePhysicalMemory/1MB,1))
  Start-Sleep -Seconds 6
}
$wall = [math]::Round(((Get-Date) - $t0).TotalSeconds, 1)
$j = Get-Content $o -Raw
$ob = $null; try { $ob = $j | ConvertFrom-Json } catch {}
Write-Output ('wall_s=' + $wall)
Write-Output ('prompt_tok=' + $ob.usage.prompt_tokens + ' cached=' + $ob.usage.prompt_tokens_details.cached_tokens)
Write-Output ('read_tok_s=' + [math]::Round($ob.timings.prompt_per_second,1) + ' decode_tok_s=' + [math]::Round($ob.timings.predicted_per_second,1) + ' gen=' + $ob.usage.completion_tokens)
if ($ob.choices) { Write-Output ('NEEDLE: ' + (([string]$ob.choices[0].message.content) -replace '\s+',' ')) }
$used = $samples | ForEach-Object { $_[0] }
$free = $samples | ForEach-Object { $_[1] }
Write-Output ('vram_used_MiB during run: first=' + $used[0] + ' max=' + ($used | Measure-Object -Maximum).Maximum + ' last=' + $used[-1])
Write-Output ('freeRAM_GB during run: min=' + ($free | Measure-Object -Minimum).Minimum + ' last=' + $free[-1])
$fs=[System.IO.File]::Open('C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-ud-q4_k_xl.log','Open','Read','ReadWrite'); [void]$fs.Seek($mark,[System.IO.SeekOrigin]::Begin); $sr=New-Object System.IO.StreamReader($fs); $t=$sr.ReadToEnd(); $sr.Close(); $fs.Close()
Write-Output '--- engine log (probe) ---'; Write-Output $t
Write-Output 'MAXCTX2-DONE'
