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

function Read-DiskManifestVersion([string]$dir) {
  if (-not $dir) { return '' }
  $mf = Join-Path $dir 'manifest.json'
  if (-not (Test-Path -LiteralPath $mf)) { return '' }
  try {
    $m = [IO.File]::ReadAllText($mf, [Text.Encoding]::UTF8) | ConvertFrom-Json
    if ($m -and $m.version) { return ([string]$m.version).Trim() }
  } catch {}
  return ''
}

function Find-BrowserExtensionPath([string]$extId) {
  $cleanId = [string]$extId
  if ($cleanId -notmatch '^[a-p]{32}$') { return $null }

  $roots = @()
  if ($env:ECP_NATIVE_TEST_USER_DATA_ROOTS) {
    $roots = $env:ECP_NATIVE_TEST_USER_DATA_ROOTS.Split(';') | ForEach-Object { $_.Trim() } | Where-Object { $_ }
  } else {
    $roots = @(
      (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data'),
      (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data'),
      (Join-Path $env:LOCALAPPDATA 'CocCoc\Browser\User Data'),
      (Join-Path $env:LOCALAPPDATA 'BraveSoftware\Brave-Browser\User Data')
    )
  }

  foreach ($root in $roots) {
    if (-not (Test-Path -LiteralPath $root)) { continue }
    $profiles = Get-ChildItem -LiteralPath $root -Directory -ErrorAction SilentlyContinue | Where-Object {
      $_.Name -eq 'Default' -or
      $_.Name -like 'Profile *' -or
      (Test-Path -LiteralPath (Join-Path $_.FullName 'Secure Preferences')) -or
      (Test-Path -LiteralPath (Join-Path $_.FullName 'Preferences'))
    }
    foreach ($prof in $profiles) {
      foreach ($pfName in @('Secure Preferences', 'Preferences')) {
        $pfPath = Join-Path $prof.FullName $pfName
        if (-not (Test-Path -LiteralPath $pfPath)) { continue }
        try {
          $j = [IO.File]::ReadAllText($pfPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
          $settings = $j.extensions.settings
          if (-not $settings) { continue }
          $prop = $settings.PSObject.Properties[$cleanId]
          if (-not $prop -or -not $prop.Value -or -not $prop.Value.path) { continue }
          $ePath = [string]$prop.Value.path
          $mf = Join-Path $ePath 'manifest.json'
          if (-not (Test-Path -LiteralPath $mf)) { continue }
          $m = [IO.File]::ReadAllText($mf, [Text.Encoding]::UTF8) | ConvertFrom-Json
          if (-not $m -or [int]$m.manifest_version -ne 3) { continue }
          $mName = [string]$m.name
          if ($mName -eq 'Ho-tro-ECP' -or $mName -like 'ECP*') {
            return ([IO.Path]::GetFullPath($ePath)).TrimEnd([char]92)
          }
        } catch {}
      }
    }
  }
  return $null
}

function Resolve-TargetDirs([string]$extId) {
  if ($env:ECP_NATIVE_TEST_INSTALL_DIR) {
    $inst = ([IO.Path]::GetFullPath($env:ECP_NATIVE_TEST_INSTALL_DIR)).TrimEnd([char]92)
    return @{ installDir = $inst; extDir = (Join-Path $inst 'extension'); sidecarDir = $inst; resolvedBy = 'env' }
  }

  $foundExt = Find-BrowserExtensionPath $extId
  if ($foundExt) {
    $leaf = Split-Path -Leaf $foundExt
    $parent = Split-Path -Parent $foundExt
    if ($leaf -ieq 'extension' -and (Split-Path -Leaf $parent) -ieq 'dist') {
      return @{ installDir = (Split-Path -Parent $parent); extDir = $foundExt; sidecarDir = $null; resolvedBy = 'extensionId' }
    }
    if ($leaf -ieq 'extension') {
      return @{ installDir = $parent; extDir = $foundExt; sidecarDir = $parent; resolvedBy = 'extensionId' }
    }
    return @{ installDir = $foundExt; extDir = $foundExt; sidecarDir = $null; resolvedBy = 'extensionId' }
  }

  $hostDir = $scriptDirRoot
  $inst = Split-Path -Parent $hostDir
  $stdExt = Join-Path $inst 'extension'
  if (Test-Path -LiteralPath (Join-Path $stdExt 'manifest.json')) {
    return @{ installDir = $inst; extDir = $stdExt; sidecarDir = $inst; resolvedBy = 'scriptDir' }
  }
  $devExt = Join-Path $inst 'dist\extension'
  if (Test-Path -LiteralPath (Join-Path $devExt 'manifest.json')) {
    return @{ installDir = $inst; extDir = $devExt; sidecarDir = $null; resolvedBy = 'scriptDir' }
  }
  return @{ installDir = $inst; extDir = $stdExt; sidecarDir = $inst; resolvedBy = 'scriptDir' }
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

$hostVersion = '1.5.0'

try {
  $msg = Read-NativeMessage
  if ($null -eq $msg) { exit 0 }

  $dirs = Resolve-TargetDirs ([string]$msg.extensionId)
  $installDir = $dirs.installDir
  $extDir = $dirs.extDir

  $action = [string]$msg.action
  if ($action -eq 'ping') {
    Send-NativeMessage ([ordered]@{
      type = 'pong'
      ok = $true
      hostVersion = $hostVersion
      installDir = $installDir
      extensionDir = $extDir
      resolvedBy = $dirs.resolvedBy
      diskVersion = (Read-DiskManifestVersion $extDir)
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
  $extParent = Split-Path -Parent $extDir
  $backupDir = Join-Path $extParent ".ecp-ext-backup-$stamp"

  New-Item -ItemType Directory -Path $tempRoot -Force | Out-Null
  New-Item -ItemType Directory -Path $extractDir -Force | Out-Null

  try {
    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'downloading'
      message = 'Dang tai ban cap nhat tu GitHub...'
    })

    if ($localTestZip) {
      if (-not (Test-Path -LiteralPath $localTestZip)) {
        throw 'Khong tim thay goi zip cuc bo de kiem thu.'
      }
      Copy-Item -LiteralPath $localTestZip -Destination $zipFile -Force | Out-Null
    } else {
      Invoke-WebRequest -UseBasicParsing -Uri $zipUrl -OutFile $zipFile -Headers @{ 'User-Agent' = "Ho-tro-ECP-NativeUpdater/$hostVersion" } | Out-Null
    }

    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'extracting'
      message = 'Dang kiem tra va giai nen goi cap nhat...'
    })

    [System.IO.Compression.ZipFile]::ExtractToDirectory($zipFile, $extractDir)

    $candidateExt = $null
    if (Test-Path -LiteralPath (Join-Path $extractDir 'extension\manifest.json')) {
      $candidateExt = Join-Path $extractDir 'extension'
    } elseif (Test-Path -LiteralPath (Join-Path $extractDir 'manifest.json')) {
      $candidateExt = $extractDir
    } else {
      $found = Get-ChildItem -LiteralPath $extractDir -Filter 'manifest.json' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
      if ($found) { $candidateExt = $found.Directory.FullName }
    }

    if (-not $candidateExt) {
      throw 'Goi cap nhat thieu extension/manifest.json.'
    }

    $manifestObj = [IO.File]::ReadAllText((Join-Path $candidateExt 'manifest.json'), [Text.Encoding]::UTF8) | ConvertFrom-Json
    $newVersion = ([string]$manifestObj.version).Trim()
    if (-not $newVersion -or [int]$manifestObj.manifest_version -ne 3) {
      throw 'manifest.json trong goi cap nhat khong hop le.'
    }

    Send-NativeMessage ([ordered]@{
      type = 'progress'
      stage = 'installing'
      message = "Dang thay the tep tien ich len v$newVersion..."
    })

    if (-not (Test-Path -LiteralPath $extParent)) {
      New-Item -ItemType Directory -Path $extParent -Force | Out-Null
    }

    $normHost = ([IO.Path]::GetFullPath($scriptDirRoot)).TrimEnd([char]92).ToLowerInvariant()
    $normExt = ([IO.Path]::GetFullPath($extDir)).TrimEnd([char]92).ToLowerInvariant()
    $hostInsideExt = ($normHost -eq $normExt) -or $normHost.StartsWith($normExt + '\')

    if ($hostInsideExt -and (Test-Path -LiteralPath $extDir)) {
      # Preserve running native-updater folder when hosted inside extensionDir
      New-Item -ItemType Directory -Path $backupDir -Force | Out-Null
      try {
        Get-ChildItem -LiteralPath $extDir -Force | Where-Object { $_.Name -ine 'native-updater' } | ForEach-Object {
          Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $backupDir $_.Name) -Recurse -Force | Out-Null
        }
        Get-ChildItem -LiteralPath $extDir -Force | Where-Object { $_.Name -ine 'native-updater' } | ForEach-Object {
          Remove-Item -LiteralPath $_.FullName -Recurse -Force | Out-Null
        }
        Get-ChildItem -LiteralPath $candidateExt -Force | ForEach-Object {
          Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $extDir $_.Name) -Recurse -Force | Out-Null
        }
      } catch {
        if (Test-Path -LiteralPath $backupDir) {
          Get-ChildItem -LiteralPath $extDir -Force | Where-Object { $_.Name -ine 'native-updater' } | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Out-Null
          }
          Get-ChildItem -LiteralPath $backupDir -Force | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $extDir $_.Name) -Recurse -Force | Out-Null
          }
        }
        throw
      }
    } else {
      $stagedSwap = Join-Path $extParent ".ecp-ext-new-$stamp"
      Copy-Item -LiteralPath $candidateExt -Destination $stagedSwap -Recurse -Force | Out-Null

      $movedOld = $false
      if (Test-Path -LiteralPath $extDir) {
        Move-DirWithRetry $extDir $backupDir
        $movedOld = $true
      }

      try {
        Move-DirWithRetry $stagedSwap $extDir
      } catch {
        if ($movedOld -and (Test-Path -LiteralPath $backupDir) -and -not (Test-Path -LiteralPath $extDir)) {
          try { Move-DirWithRetry $backupDir $extDir } catch {}
        }
        throw
      }
    }

    $writtenManifestPath = Join-Path $extDir 'manifest.json'
    if (-not (Test-Path -LiteralPath $writtenManifestPath)) {
      throw "Khong thay manifest.json sau khi cap nhat tai: $extDir"
    }
    try { (Get-Item -LiteralPath $writtenManifestPath).LastWriteTime = Get-Date } catch {}
    $writtenVer = Read-DiskManifestVersion $extDir
    if ($writtenVer -ne $newVersion) {
      throw "Xac minh sau cap nhat that bai: mong doi v$newVersion nhung thu muc $extDir dang la v$writtenVer."
    }

    # Refresh sidecar docs & scripts in sidecarDir (if standard install layout)
    if ($dirs.sidecarDir -and (Test-Path -LiteralPath $dirs.sidecarDir)) {
      $sidecars = @('HUONG_DAN_SU_DUNG.html', 'HUONG_DAN_CAI_DAT.txt', 'CapNhat-ECP.bat', 'CaiDat-CapNhatTuDong.bat')
      foreach ($sc in $sidecars) {
        $scSrc = Join-Path $extractDir $sc
        if (Test-Path -LiteralPath $scSrc) {
          try { Copy-Item -LiteralPath $scSrc -Destination (Join-Path $dirs.sidecarDir $sc) -Force | Out-Null } catch {}
        }
      }
    }

    # Safely self-refresh native-updater host scripts when bundled in release zip
    if ($env:ECP_NATIVE_SKIP_SELF_UPDATE -ne '1') {
      foreach ($hf in @('host.ps1', 'host.cmd')) {
        $hSrc = Join-Path $extractDir ("native-updater\$hf")
        $hDst = Join-Path $scriptDirRoot $hf
        if ((Test-Path -LiteralPath $hSrc) -and (Test-Path -LiteralPath $scriptDirRoot)) {
          try {
            $normSrc = [IO.Path]::GetFullPath($hSrc).ToLowerInvariant()
            $normDst = [IO.Path]::GetFullPath($hDst).ToLowerInvariant()
            if ($normSrc -ne $normDst) {
              Copy-Item -LiteralPath $hSrc -Destination $hDst -Force | Out-Null
            }
          } catch {}
        }
      }
    }

    if (Test-Path -LiteralPath $backupDir) {
      try { Remove-Item -LiteralPath $backupDir -Recurse -Force -ErrorAction SilentlyContinue | Out-Null } catch {}
    }

    Send-NativeMessage ([ordered]@{
      type = 'done'
      ok = $true
      version = $newVersion
      extensionDir = $extDir
      resolvedBy = $dirs.resolvedBy
      message = "Cap nhat thanh cong len v$newVersion!"
    })
  } finally {
    if (Test-Path -LiteralPath $tempRoot) {
      try { Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue | Out-Null } catch {}
    }
  }
} catch {
  Send-NativeMessage ([ordered]@{
    type = 'done'
    ok = $false
    error = [string]$_.Exception.Message
  })
}
