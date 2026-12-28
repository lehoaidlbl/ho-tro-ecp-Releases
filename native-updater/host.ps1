$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem | Out-Null

$stdin = [Console]::OpenStandardInput()
$stdout = [Console]::OpenStandardOutput()
$utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Read-ExactBytes([System.IO.Stream]$stream, [int]$count) {
  $buf = New-Object byte[] $count
  $offset = 0
  while ($offset -lt $count) {
    $read = $stream.Read($buf, $offset, $count - $offset)
    if ($read -le 0) {
      if ($offset -eq 0) { return $null }
      throw 'Unexpected EOF reading Native Messaging frame.'
    }
    $offset += $read
  }
  return $buf
}

function Read-NativeMessage {
  $lenBytes = Read-ExactBytes $stdin 4
  if ($null -eq $lenBytes) { return $null }
  $length = [BitConverter]::ToUInt32($lenBytes, 0)
  if ($length -eq 0 -or $length -gt 1048576) {
    throw "Invalid Native Messaging frame length: $length"
  }
  $payloadBytes = Read-ExactBytes $stdin ([int]$length)
  if ($null -eq $payloadBytes) { return $null }
  $jsonText = $utf8NoBom.GetString($payloadBytes)
  return ($jsonText | ConvertFrom-Json)
}

function Send-NativeMessage($obj) {
  $json = $obj | ConvertTo-Json -Compress -Depth 6
  $payloadBytes = $utf8NoBom.GetBytes($json)
  $lenBytes = [BitConverter]::GetBytes([UInt32]$payloadBytes.Length)
  $stdout.Write($lenBytes, 0, 4)
  $stdout.Write($payloadBytes, 0, $payloadBytes.Length)
  $stdout.Flush()
}

$scriptDirRoot = $PSScriptRoot

function Resolve-TargetDirs {
  if ($env:ECP_NATIVE_TEST_INSTALL_DIR) {
    $inst = $env:ECP_NATIVE_TEST_INSTALL_DIR
    return @{ installDir = $inst; extDir = (Join-Path $inst 'extension') }
  }
  $hostDir = $scriptDirRoot
  $inst = Split-Path -Parent $hostDir
  $stdExt = Join-Path $inst 'extension'
  if (Test-Path (Join-Path $stdExt 'manifest.json')) {
    return @{ installDir = $inst; extDir = $stdExt }
  }
  $devExt = Join-Path $inst 'dist\extension'
  if (Test-Path (Join-Path $devExt 'manifest.json')) {
    return @{ installDir = $inst; extDir = $devExt }
  }
  return @{ installDir = $inst; extDir = $stdExt }
}

function Move-DirWithRetry([string]$src, [string]$dst) {
  $attempts = 5
  for ($i = 1; $i -le $attempts; $i++) {
    try {
      Move-Item -Path $src -Destination $dst -Force | Out-Null
      return
    } catch {
      if ($i -eq $attempts) { throw }
      Start-Sleep -Milliseconds 350 | Out-Null
    }
  }
}

$dirs = Resolve-TargetDirs
$installDir = $dirs.installDir
$extDir = $dirs.extDir
$hostVersion = '1.4.0'

try {
  $msg = Read-NativeMessage
  if ($null -eq $msg) { exit 0 }

  $action = [string]$msg.action
  if ($action -eq 'ping') {
    Send-NativeMessage ([ordered]@{
      type = 'pong'
      ok = $true
      hostVersion = $hostVersion
      installDir = $installDir
      extensionDir = $extDir
    })
    exit 0
  }

  if ($action -ne 'update') {
    Send-NativeMessage ([ordered]@{
      type = 'done'
      ok = $false
      error = "Hanh dong khong hop le: $action"
    })
    exit 0
  }

  $localTestZip = [string]$env:ECP_NATIVE_TEST_LOCAL_ZIP
  $zipUrl = [string]$msg.zipUrl
  $allowedRe = '^https://github\.com/lehoaidlbl/ho-tro-ecp-Releases/releases/download/[^\s"''<>?#]+\.zip$'

  if (-not $localTestZip) {
    if (-not $zipUrl -or $zipUrl.Contains('..') -or -not ($zipUrl -match $allowedRe)) {
      Send-NativeMessage ([ordered]@{
        type = 'done'
        ok = $false
        error = 'URL goi cap nhat khong nam trong kho phat hanh chinh thuc.'
      })
      exit 0
    }
  }

  $stamp = Get-Date -Format 'yyyyMMddHHmmssfff'
  $tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) "ho-tro-ecp-update-$stamp"
  $zipFile = Join-Path $tempRoot 'pkg.zip'
  $extractDir = Join-Path $tempRoot 'extract'
  $backupDir = Join-Path $installDir ".ecp-ext-backup-$stamp"

  New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
  New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

  try {
    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'downloading'
      message = 'Dang tai ban cap nhat tu GitHub...'
    })

    if ($localTestZip) {
      if (-not (Test-Path $localTestZip)) {
        throw 'Khong tim thay goi zip cuc bo de kiem thu.'
      }
      Copy-Item -Path $localTestZip -Destination $zipFile -Force | Out-Null
    } else {
      Invoke-WebRequest -UseBasicParsing -Uri $zipUrl -OutFile $zipFile -Headers @{ 'User-Agent' = 'Ho-tro-ECP-NativeUpdater/1.4.0' } | Out-Null
    }

    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'extracting'
      message = 'Dang kiem tra va giai nen goi cap nhat...'
    })

    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $extractDir)

    $candidateExt = $null
    if (Test-Path (Join-Path $extractDir 'extension\manifest.json')) {
      $candidateExt = Join-Path $extractDir 'extension'
    } elseif (Test-Path (Join-Path $extractDir 'manifest.json')) {
      $candidateExt = $extractDir
    } else {
      $found = Get-ChildItem -Path $extractDir -Filter 'manifest.json' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($found) { $candidateExt = $found.Directory.FullName }
    }

    if (-not $candidateExt) {
      throw 'Goi cap nhat thieu extension/manifest.json.'
    }

    $manifestObj = Get-Content -Path (Join-Path $candidateExt 'manifest.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    $newVersion = [string]$manifestObj.version
    if (-not $newVersion -or [int]$manifestObj.manifest_version -ne 3) {
      throw 'manifest.json trong goi cap nhat khong hop le.'
    }

    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'installing'
      message = "Dang thay the tep tien ich len v$newVersion..."
    })

    if (-not (Test-Path $installDir)) {
      New-Item -ItemType Directory -Path $installDir -Force | Out-Null
    }

    $extParent = Split-Path -Parent $extDir
    if (-not (Test-Path $extParent)) {
      New-Item -ItemType Directory -Path $extParent -Force | Out-Null
    }

    $stagedSwap = Join-Path $extParent ".ecp-ext-new-$stamp"
    Copy-Item -Path $candidateExt -Destination $stagedSwap -Recurse -Force | Out-Null

    $movedOld = $false
    if (Test-Path $extDir) {
      Move-DirWithRetry $extDir $backupDir
      $movedOld = $true
    }

    try {
      Move-DirWithRetry $stagedSwap $extDir
    } catch {
      if ($movedOld -and (Test-Path $backupDir) -and -not (Test-Path $extDir)) {
        try { Move-DirWithRetry $backupDir $extDir } catch {}
      }
      throw
    }

    # Refresh sidecar docs & scripts in installDir (never overwrite running host.cmd / host.ps1)
    $sidecars = @('HUONG_DAN_SU_DUNG.html', 'HUONG_DAN_CAI_DAT.txt', 'CapNhat-ECP.bat', 'CaiDat-CapNhatTuDong.bat')
    foreach ($sc in $sidecars) {
      $scSrc = Join-Path $extractDir $sc
      if (Test-Path $scSrc) {
        try { Copy-Item -Path $scSrc -Destination (Join-Path $installDir $sc) -Force | Out-Null } catch {}
      }
    }

    if (Test-Path $backupDir) {
      try { Remove-Item -Path $backupDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null } catch {}
    }

    Send-NativeMessage ([ordered]@{
      type = 'done'
      ok = $true
      version = $newVersion
      message = "Cap nhat thanh cong len v$newVersion!"
    })
  } finally {
    if (Test-Path $tempRoot) {
      try { Remove-Item -Path $tempRoot -Recurse -Force -ErrorAction SilentlyContinue | Out-Null } catch {}
    }
  }
} catch {
  Send-NativeMessage ([ordered]@{
    type = 'done'
    ok = $false
    error = [string]$_.Exception.Message
  })
}
