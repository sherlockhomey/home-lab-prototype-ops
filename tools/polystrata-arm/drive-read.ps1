# Measure what a box's NVMe can actually sustain, in the shape the engine reads it.
# Additive only: opens the file for read with WriteThrough (0x80000000), which defeats the
# system cache, and jumps to random offsets so nothing stays resident. Nothing is written.
#
# Why the shape matters: PolyStrata pulls experts as blobs (33 GiB / 24576 experts =
# ~1.34 MiB each), and a scattered 1.34 MiB pattern on MSI2 sustained 0.60 GiB/s against
# 1.74 GiB/s sequential. A sequential-only number understates the real floor by 3x.
#
#   powershell -ExecutionPolicy Bypass -File drive-read.ps1 -Path <path-to-a-shard.gguf>
param(
  [Parameter(Mandatory=$true)][string]$Path,
  [double]$Seconds = 40
)
$len = (Get-Item $Path).Length

function Measure-Read([string]$name, [int]$chunkBytes, [int]$seekEvery, [double]$seconds) {
  # SequentialScan = 0x08000000, WriteThrough = 0x80000000 (the cache-defeating one)
  $raw = 0x80000000
  if ($seekEvery -gt 1) { $raw = $raw -bor 0x08000000 }
  $opts = [System.IO.FileOptions]$raw
  $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4MB, $opts)
  $buf = New-Object byte[] $chunkBytes
  $total = [int64]0; $n = 0
  $rnd = New-Object System.Random 12345
  $sw = [System.Diagnostics.Stopwatch]::StartNew()
  while ($sw.Elapsed.TotalSeconds -lt $seconds) {
    if ($seekEvery -gt 0 -and ($n % $seekEvery) -eq 0) {
      $where = [int64]$rnd.Next(0, [int](($len - 2GB) / 1MB)) * 1MB
      [void]$fs.Seek($where, [System.IO.SeekOrigin]::Begin)
    }
    $got = $fs.Read($buf, 0, $buf.Length)
    if ($got -le 0) { break }
    $total += $got; $n++
  }
  $sw.Stop(); $fs.Close()
  $gbs = [math]::Round(($total/1GB)/$sw.Elapsed.TotalSeconds, 2)
  Write-Output ($name + ': ' + [math]::Round($total/1GB,2) + ' GiB in ' + [math]::Round($sw.Elapsed.TotalSeconds,1) + ' s = ' + $gbs + ' GiB/s (chunk ' + [math]::Round($chunkBytes/1KB) + ' KiB, ' + $n + ' reads)')
}

Measure-Read 'sequential 4 MiB, seek every 8  ' 4194304 8 $Seconds
Measure-Read 'scattered 1.34 MiB, every read  ' 1409024 1 $Seconds
Measure-Read 'scattered 1.34 MiB, every 4     ' 1409024 4 $Seconds
Write-Output ('free RAM after: ' + [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB,1) + ' GiB')

# The comparison to make, once you have both numbers:
#   (GB the engine's prefill plan says a prompt reads)  /  (measured wall seconds)
# if that lands within ~10% of the sequential figure, the box is drive-bound and no engine
# flag will speed up a cold prompt. On MSI2: 988 GB / 608.9 s = 1.62 GB/s vs 1.74 ceiling.
