# Sequential arm driver. Arm list line: label|add-args|remove-args|env|xl(warm|cold)|quality(q)
param([string]$List = 'arms.txt', [string]$Only = '', [string]$Base = 'C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-bench-base.json')
$ErrorActionPreference = 'Continue'
$here = $PSScriptRoot
$VALUE_FLAGS = @('--model','--max-context','--expert-profile','--conversation-cache-mib','--kv','--window',
  '--prompt-batch','--ram-experts-mib','--vram-reserve-mib','--prompt-cache','--prompt-cache-every',
  '--lookup','--expert-swaps','--cpu-share','--tail-skip','--stage-mib','--stage-read-mib','--cache-bias',
  '--threads','--conversation-cache-slots','--draft-vocab','--attn-requant','--kv-resident')

foreach ($line in (Get-Content (Join-Path $here $List) | Where-Object { $_ -and $_ -notmatch '^#' })) {
  $f = $line -split '\|'
  $label = ('' + $f[0]).Trim(); $add = ('' + $f[1]).Trim(); $rem = ('' + $f[2]).Trim(); $envt = ('' + $f[3]).Trim(); $xl = ('' + $f[4]).Trim(); $quality = ('' + $f[5]).Trim()
  if ($rem -eq 'none') { $rem = '' }
  if ($add -eq 'none') { $add = '' }
  if ($envt -eq 'none') { $envt = '' }
  if ($Only) { $want = $Only -split ','; if ($want -notcontains $label) { continue } }
  Write-Output ('==================== ARM ' + $label + ' ====================')
  $cfgPath = $Base
  if ($add -or $rem -or $envt) {
    $cfg = Get-Content $Base -Raw | ConvertFrom-Json
    $drop = @()
    $rm = @(); if ($rem) { $rm = $rem -split '\s+' }
    for ($i = 0; $i -lt $cfg.args.Count; $i++) {
      if ($rm -contains $cfg.args[$i]) { $drop += $i; if ($VALUE_FLAGS -contains $cfg.args[$i]) { $drop += ($i + 1) } }
    }
    $drop = $drop | Sort-Object -Unique
    $a2 = @(); for ($i = 0; $i -lt $cfg.args.Count; $i++) { if (-not ($drop -contains $i)) { $a2 += $cfg.args[$i] } }
    if ($add) { foreach ($x in ($add -split '\s+')) { $a2 += $x } }
    $cfg.args = $a2
    if ($envt) {
      $e = [ordered]@{}
      foreach ($pair in ($envt -split ';')) { $kv = $pair -split '='; $e[$kv[0].Trim()] = $kv[1].Trim() }
      $cfg | Add-Member -NotePropertyName env -NotePropertyValue $e -Force
    }
    $cfgPath = 'C:\Users\Garnell\repos\PolyStrata\terminal\strata-tiel-arm-' + $label + '.json'
    $json = $cfg | ConvertTo-Json -Depth 8
    [System.IO.File]::WriteAllText($cfgPath, $json)
    Write-Output ('config: ' + $cfgPath)
    Write-Output ('args: ' + ($cfg.args -join ' '))
    if ($cfg.env) { Write-Output ('env: ' + (($cfg.env.PSObject.Properties | ForEach-Object { $_.Name + '=' + $_.Value }) -join ' ')) }
  }
  $argl = @('-ExecutionPolicy','Bypass','-File',(Join-Path $here 'run-arm.ps1'),'-Label',$label,'-Config',$cfgPath,'-XLBlocks','1000')
  if ($xl -eq 'warm') { $argl += '-XlWarm' }
  if ($quality -eq 'q') { $argl += '-Quality' }
  & powershell @argl 2>&1 | Out-String -Width 200 | Write-Output
  Write-Output ('==================== END ' + $label + ' ====================')
}
Write-Output 'ALL-ARMS-DONE'
