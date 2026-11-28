param([string]$List = 'arms.txt', [string]$Tag = 'run1')
$here = $PSScriptRoot
$out = Join-Path $here ($Tag + '.log')
Start-Process -FilePath 'powershell.exe' -ArgumentList @('-ExecutionPolicy','Bypass','-File',(Join-Path $here 'drive.ps1'),'-List',$List) -WorkingDirectory $here -WindowStyle Hidden -RedirectStandardOutput $out -RedirectStandardError ($Tag + '.err.txt')
Write-Output ('launched, log=' + $out)
