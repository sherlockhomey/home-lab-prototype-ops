# Build one MSI2 arm config from the base, setting an ENGINE ENV VARIABLE (and optionally engine args).
# The serve layer passes the config's "env" block to strata.exe (serve/server.py child_env).
param(
  [Parameter(Mandatory=$true)][string]$Label,
  [string]$Add = '',
  [string]$Remove = '',
  [string]$Env = '',
  [string]$Base = 'C:\Users\Garnell\playground\msi2-arm\strata-msi2-base.json'
)
$VALUE_FLAGS = @('--max-context','--expert-profile','--kv','--expert-cache','--prefill','--draft','--draft-model',
  '--draft-fallback','--mtp-draft-vocab','--spec','--draft-conf','--draft-cap','--conversation-cache-mib',
  '--conversation-cache-slots','--conversation-cache-min-free-mib','--conversation-cache-min-tokens',
  '--conversation-cache-park-gain','--prompt-cache','--prompt-cache-every','--pool-workers','--pool-affinity',
  '--host-core','--adapt-swaps','--adapt-min-gain','--ram-keep-gib','--vram-reserve-mib','--short-read',
  '--suffix-draft','--lookup-max-t','--mtp-max-t','--kv-resident','--pcie-frac','--ple-io','--memory-limit-mib')
$cfg = Get-Content $Base -Raw | ConvertFrom-Json
$rm = @(); if ($Remove) { $rm = $Remove -split '\s+' }
$drop = @()
for ($i = 0; $i -lt $cfg.args.Count; $i++) {
  if ($rm -contains $cfg.args[$i]) { $drop += $i; if ($VALUE_FLAGS -contains $cfg.args[$i]) { $drop += ($i + 1) } }
}
$drop = $drop | Sort-Object -Unique
$a2 = @(); for ($i = 0; $i -lt $cfg.args.Count; $i++) { if (-not ($drop -contains $i)) { $a2 += $cfg.args[$i] } }
if ($Add) { foreach ($x in ($Add -split '\s+(?=(?:[^"]*"[^"]*")*[^"]*$)')) { $t = $x.Trim('"'); if ($t) { $a2 += $t } } }
$cfg.args = $a2
$seen = @{}
for ($i = 0; $i -lt $a2.Count; $i++) { if ($a2[$i] -like '--*') { $seen[$a2[$i]] = $i } }
$dup = @()
foreach ($k in $seen.Keys) { for ($i = 0; $i -lt $a2.Count; $i++) { if ($a2[$i] -eq $k -and $i -ne $seen[$k]) { $dup += $i; if ($VALUE_FLAGS -contains $k) { $dup += ($i + 1) } } } }
$dup = $dup | Sort-Object -Unique
if ($dup) { $a3 = @(); for ($i = 0; $i -lt $a2.Count; $i++) { if (-not ($dup -contains $i)) { $a3 += $a2[$i] } }; $cfg.args = $a3 }
if ($Add) {
  $armTok = @(); foreach ($x in ($Add -split '\s+(?=(?:[^"]*"[^"]*")*[^"]*$)')) { $t = $x.Trim('"'); if ($t) { $armTok += $t } }
  $cfg | Add-Member -Force -NotePropertyName user_args -NotePropertyValue $armTok
} else {
  $cfg | Add-Member -Force -NotePropertyName user_args -NotePropertyValue @()
}
# env block: "NAME=VALUE;NAME2=VALUE2"
$envMap = [ordered]@{}
if ($cfg.env) { foreach ($kv in ($cfg.env | ConvertTo-Json)) {} }
if ($Env) {
  foreach ($pair in ($Env -split ';')) {
    $pair = $pair.Trim(); if (-not $pair) { continue }
    $n, $v = $pair -split '=', 2
    $envMap[$n.Trim()] = $v.Trim()
  }
}
if ($envMap.Count) { $cfg | Add-Member -Force -NotePropertyName env -NotePropertyValue ([pscustomobject]$envMap) }
$cfgPath = 'C:\Users\Garnell\playground\msi2-arm\strata-msi2-' + $Label + '.json'
[System.IO.File]::WriteAllText($cfgPath, ($cfg | ConvertTo-Json -Depth 8))
Write-Output ('WROTE ' + $cfgPath)
Write-Output ('ARGS ' + ($cfg.args -join ' '))
Write-Output ('ENV ' + (($envMap.Keys | ForEach-Object { $_ + '=' + $envMap[$_] }) -join ' '))
