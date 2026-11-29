# What the drive really does, measured two ways while the engine sits idle:
#  (a) one long sequential stream, (b) scattered 1.34 MiB reads, which is how the
#      engine pulls expert blobs (33 GiB / 24576 blobs = 1.34 MiB each).
# WriteThrough (0x80000000) on a read defeats the system cache. Nothing is written.
$path = 'C:\Users\Garnell\repos\PolyStrata-data\models\IQ2_XS\Qwen3.8-Flash-Next-GSQ-RCO-IQ2_XS-00002-of-00002.gguf'
$len = (Get-Item $path).Length

function Measure-Read([string]$name, [int]$chunkBytes, [int]$seekEvery, [double]$seconds) {
  # SequentialScan = 0x08000000, WriteThrough = 0x80000000 (defeats the cache)
  $raw = 0x80000000
  if ($seekEvery -gt 1) { $raw = $raw -bor 0x08000000 }
  $opts = [System.IO.FileOptions]$raw
  $fs = New-Object System.IO.FileStream($path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite, 4MB, $opts)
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
  $secs = [math]::Round($sw.Elapsed.TotalSeconds, 1)
  $gbs = [math]::Round(($total/1GB)/$sw.Elapsed.TotalSeconds, 2)
  Write-Output ($name + ': ' + [math]::Round($total/1GB,2) + ' GiB in ' + $secs + ' s = ' + $gbs + ' GiB/s (chunk ' + [math]::Round($chunkBytes/1KB) + ' KiB, ' + $n + ' reads)')
}

Measure-Read 'sequential 4 MiB, seek every 8 '  4194304 8  40
Measure-Read 'scattered 1.34 MiB, every read   ' 1409024 1  40
Measure-Read 'scattered 1.34 MiB, every 4      ' 1409024 4  40
Write-Output ('free RAM after: ' + [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory/1MB,1) + ' GiB')
