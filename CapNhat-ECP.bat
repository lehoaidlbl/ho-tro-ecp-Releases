@echo off
setlocal
chcp 65001 >nul
title Cap nhat Tien ich Ho-tro-ECP
set "ECP_BAT_PATH=%~f0"
set "ECP_BASE_DIR=%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "[Console]::OutputEncoding = [Text.Encoding]::UTF8; $raw = [IO.File]::ReadAllText($env:ECP_BAT_PATH, [Text.Encoding]::UTF8); $tag = '#__ECP_' + 'UPDATER_PS__'; $idx = $raw.LastIndexOf($tag); if ($idx -lt 0) { throw 'Khong tim thay ma cap nhat trong file .bat' }; & ([ScriptBlock]::Create($raw.Substring($idx))) $env:ECP_BASE_DIR"
set "EXITCODE=%ERRORLEVEL%"
echo.
if not "%ECP_UPDATER_NO_PAUSE%"=="1" pause
exit /b %EXITCODE%
#__ECP_UPDATER_PS__
param([string]$BaseDir)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression.FileSystem

$Repo = if ($env:ECP_UPDATER_REPO) { $env:ECP_UPDATER_REPO.Trim() } else { 'lehoaidlbl/ho-tro-ecp-Releases' }
$CheckOnly = ($env:ECP_UPDATER_CHECK_ONLY -eq '1')
$Force = ($env:ECP_UPDATER_FORCE -eq '1')
$LocalZip = if ($env:ECP_UPDATER_LOCAL_ZIP) { $env:ECP_UPDATER_LOCAL_ZIP.Trim() } else { '' }

function Normalize-Version {
  param([string]$Raw)
  if (-not $Raw) { return '' }
  $s = $Raw.Trim()
  if ($s.StartsWith('v') -or $s.StartsWith('V')) { $s = $s.Substring(1) }
  $plusIdx = $s.IndexOf('+')
  if ($plusIdx -ge 0) { $s = $s.Substring(0, $plusIdx) }
  return $s.Trim()
}

function Compare-Semver {
  param([string]$A, [string]$B)
  $na = Normalize-Version $A
  $nb = Normalize-Version $B
  if (-not $na -and -not $nb) { return 0 }
  if (-not $na) { return -1 }
  if (-not $nb) { return 1 }

  $dashA = $na.IndexOf('-')
  $dashB = $nb.IndexOf('-')
  $coreA = if ($dashA -ge 0) { $na.Substring(0, $dashA) } else { $na }
  $coreB = if ($dashB -ge 0) { $nb.Substring(0, $dashB) } else { $nb }
  $preA = if ($dashA -ge 0) { $na.Substring($dashA + 1) } else { '' }
  $preB = if ($dashB -ge 0) { $nb.Substring($dashB + 1) } else { '' }

  $partsA = $coreA.Split('.')
  $partsB = $coreB.Split('.')
  $maxCore = [Math]::Max([Math]::Max($partsA.Length, $partsB.Length), 3)
  for ($i = 0; $i -lt $maxCore; $i++) {
    $va = if ($i -lt $partsA.Length) { [int]$partsA[$i] } else { 0 }
    $vb = if ($i -lt $partsB.Length) { [int]$partsB[$i] } else { 0 }
    if ($va -ne $vb) {
      if ($va -gt $vb) { return 1 } else { return -1 }
    }
  }

  if (-not $preA -and -not $preB) { return 0 }
  if (-not $preA) { return 1 }
  if (-not $preB) { return -1 }
  return [string]::Compare($preA, $preB, [System.StringComparison]::Ordinal)
}

function Read-ManifestVersion {
  param([string]$ManifestFile)
  if (-not (Test-Path -LiteralPath $ManifestFile)) { return '' }
  try {
    $raw = [IO.File]::ReadAllText($ManifestFile, [Text.Encoding]::UTF8)
    $obj = $raw | ConvertFrom-Json
    if ($obj -and $obj.version) {
      return (Normalize-Version ([string]$obj.version))
    }
  } catch {}
  return ''
}

function Assert-ValidManifest {
  param([string]$ManifestFile)
  if (-not (Test-Path -LiteralPath $ManifestFile)) {
    throw "Khong tim thay manifest.json tai: $ManifestFile"
  }
  $raw = [IO.File]::ReadAllText($ManifestFile, [Text.Encoding]::UTF8)
  $obj = $raw | ConvertFrom-Json
  if (-not $obj -or -not $obj.manifest_version) {
    throw "File manifest.json khong hop le tai: $ManifestFile"
  }
  return (Normalize-Version ([string]$obj.version))
}

$CleanBase = $BaseDir.TrimEnd('\', '/')
if (-not $CleanBase) { $CleanBase = (Get-Location).Path }

$StandardExtDir = Join-Path $CleanBase 'extension'
$StandardManifest = Join-Path $StandardExtDir 'manifest.json'
$FallbackManifest = Join-Path $CleanBase 'manifest.json'
$SameAsBaseDir = $false

if (Test-Path -LiteralPath $StandardManifest) {
  $ExtDir = $StandardExtDir
  $RootDir = $CleanBase
} elseif (Test-Path -LiteralPath $FallbackManifest) {
  $ExtDir = $CleanBase
  $RootDir = Split-Path -Path $CleanBase -Parent
  $SameAsBaseDir = $true
} else {
  $ExtDir = $StandardExtDir
  $RootDir = $CleanBase
}

$LocalVer = Read-ManifestVersion (Join-Path $ExtDir 'manifest.json')
$TempDir = Join-Path ([IO.Path]::GetTempPath()) ('ecp-updater-' + [Guid]::NewGuid().ToString('N'))

Write-Host '====================================================================' -ForegroundColor Cyan
Write-Host '  CẬP NHẬT TIỆN ÍCH Ho-tro-ECP' -ForegroundColor Cyan
Write-Host '====================================================================' -ForegroundColor Cyan
Write-Host ("Thư mục tiện ích : {0}" -f $ExtDir)
Write-Host ("Phiên bản hiện tại: {0}" -f $(if ($LocalVer) { "v$LocalVer" } else { 'Chưa cài đặt' }))
Write-Host ("Nguồn phát hành  : {0}" -f $(if ($LocalZip) { $LocalZip } else { "https://github.com/$Repo" }))
Write-Host ''

try {
  $ZipPath = ''
  $RemoteVer = ''
  $ReleaseUrl = "https://github.com/$Repo/releases/latest"

  if ($LocalZip) {
    if (-not (Test-Path -LiteralPath $LocalZip)) {
      throw "Không tìm thấy file zip cục bộ: $LocalZip"
    }
    $ZipPath = (Resolve-Path -LiteralPath $LocalZip).Path
  } else {
    $ApiUrl = "https://api.github.com/repos/$Repo/releases/latest"
    $Headers = @{
      'User-Agent' = 'ECP-Extension-Updater/1.0'
      'Accept' = 'application/vnd.github+json'
    }
    Write-Host 'Đang kiểm tra bản mới nhất trên GitHub...' -ForegroundColor Yellow
    try {
      $Release = Invoke-RestMethod -Uri $ApiUrl -Headers $Headers -Method Get -TimeoutSec 20
    } catch {
      $status = 0
      try { $status = [int]$_.Exception.Response.StatusCode } catch {}
      if ($status -eq 404) {
        throw "Chưa có bản phát hành công khai nào tại: https://github.com/$Repo/releases"
      } elseif ($status -eq 403 -or $status -eq 429) {
        throw "GitHub đang tạm giới hạn lượt truy cập. Vui lòng thử lại sau ít phút."
      } else {
        throw ("Không kết nối được tới GitHub: {0}" -f $_.Exception.Message)
      }
    }

    if (-not $Release -or -not $Release.tag_name) {
      throw 'Dữ liệu phát hành trả về từ GitHub không hợp lệ.'
    }
    $RemoteVer = Normalize-Version ([string]$Release.tag_name)
    if ($Release.html_url) { $ReleaseUrl = [string]$Release.html_url }
    Write-Host ("Bản mới nhất     : v{0}" -f $RemoteVer) -ForegroundColor Green

    if ($CheckOnly) {
      if ($LocalVer -and (Compare-Semver $RemoteVer $LocalVer) -le 0) {
        Write-Host 'Kết quả: Bạn đang dùng phiên bản mới nhất.' -ForegroundColor Green
      } else {
        Write-Host ("Kết quả: Đã có phiên bản mới v{0}." -f $RemoteVer) -ForegroundColor Green
      }
      exit 0
    }

    if ($LocalVer -and -not $Force -and (Compare-Semver $RemoteVer $LocalVer) -le 0) {
      Write-Host ("Bạn đang dùng phiên bản mới nhất (v{0})." -f $LocalVer) -ForegroundColor Green
      $ans = Read-Host ("Bạn có muốn tải và ghi đè lại bản v{0} không? (Y/N)" -f $RemoteVer)
      if ($ans -notin @('y', 'Y', 'yes', 'YES')) {
        Write-Host 'Đã giữ nguyên phiên bản hiện tại.' -ForegroundColor Cyan
        exit 0
      }
    }

    $ZipAsset = $null
    if ($Release.assets) {
      $ZipAsset = $Release.assets | Where-Object { $_.name -match '^Ho-tro-ECP.*\.zip$' } | Select-Object -First 1
      if (-not $ZipAsset) {
        $ZipAsset = $Release.assets | Where-Object { $_.name -match '^ECP-TongHop-NguoiThucHien.*\.zip$' } | Select-Object -First 1
      }
      if (-not $ZipAsset) {
        $ZipAsset = $Release.assets | Where-Object { $_.name -match '\.zip$' } | Select-Object -First 1
      }
    }
    if (-not $ZipAsset -or -not $ZipAsset.browser_download_url) {
      throw "Bản phát hành v$RemoteVer không có file .zip đính kèm. Vui lòng xem: $ReleaseUrl"
    }

    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
    $ZipPath = Join-Path $TempDir 'release.zip'
    Write-Host ("Đang tải {0} ..." -f $ZipAsset.name) -ForegroundColor Yellow
    Invoke-WebRequest -Uri ([string]$ZipAsset.browser_download_url) -OutFile $ZipPath -Headers @{ 'User-Agent' = 'ECP-Extension-Updater/1.0' } -UseBasicParsing -TimeoutSec 120
  }

  if (-not (Test-Path -LiteralPath $TempDir)) {
    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
  }
  $ExtractDir = Join-Path $TempDir 'extracted'
  New-Item -ItemType Directory -Path $ExtractDir -Force | Out-Null

  Write-Host 'Đang giải nén và kiểm tra gói cài đặt...' -ForegroundColor Yellow
  [System.IO.Compression.ZipFile]::ExtractToDirectory($ZipPath, $ExtractDir)

  $PkgExtDir = Join-Path $ExtractDir 'extension'
  $PkgRootDir = $ExtractDir
  if (Test-Path -LiteralPath (Join-Path $PkgExtDir 'manifest.json')) {
    $SourceExtDir = $PkgExtDir
  } elseif (Test-Path -LiteralPath (Join-Path $ExtractDir 'manifest.json')) {
    $SourceExtDir = $ExtractDir
  } else {
    throw 'Gói tải về không chứa extension\manifest.json hợp lệ.'
  }

  $ExtractedVer = Assert-ValidManifest (Join-Path $SourceExtDir 'manifest.json')
  if (-not $RemoteVer) { $RemoteVer = $ExtractedVer }

  if ($CheckOnly) {
    Write-Host ("Gói kiểm tra hợp lệ: v{0}" -f $ExtractedVer) -ForegroundColor Green
    exit 0
  }

  Write-Host ("Đang cập nhật tiện ích lên v{0}..." -f $ExtractedVer) -ForegroundColor Yellow
  $BackupDir = Join-Path ([IO.Path]::GetDirectoryName($ExtDir)) ('.ecp-ext-backup-' + [Guid]::NewGuid().ToString('N'))

  Set-Location ([IO.Path]::GetTempPath())
  if ($SameAsBaseDir) {
    # Fallback layout: CapNhat-ECP.bat sits directly inside extension\ folder
    $SelfName = [IO.Path]::GetFileName($env:ECP_BAT_PATH)
    New-Item -ItemType Directory -Path $BackupDir -Force | Out-Null
    try {
      Get-ChildItem -LiteralPath $ExtDir -Force | Where-Object { $_.Name -ne $SelfName } | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $BackupDir $_.Name) -Recurse -Force
      }
      Get-ChildItem -LiteralPath $ExtDir -Force | Where-Object { $_.Name -ne $SelfName } | ForEach-Object {
        Remove-Item -LiteralPath $_.FullName -Recurse -Force
      }
      Get-ChildItem -LiteralPath $SourceExtDir -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $ExtDir $_.Name) -Recurse -Force
      }
      $null = Assert-ValidManifest (Join-Path $ExtDir 'manifest.json')
      Remove-Item -LiteralPath $BackupDir -Recurse -Force -ErrorAction SilentlyContinue
    } catch {
      Write-Host 'Có lỗi khi cập nhật — đang khôi phục bản cũ...' -ForegroundColor Red
      if (Test-Path -LiteralPath $BackupDir) {
        Get-ChildItem -LiteralPath $ExtDir -Force | Where-Object { $_.Name -ne $SelfName } | ForEach-Object {
          Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
        }
        Get-ChildItem -LiteralPath $BackupDir -Force | ForEach-Object {
          Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $ExtDir $_.Name) -Recurse -Force
        }
        Remove-Item -LiteralPath $BackupDir -Recurse -Force -ErrorAction SilentlyContinue
      }
      throw
    }
  } else {
    # Standard layout: atomic directory swap with backup & rollback
    $HadOld = Test-Path -LiteralPath $ExtDir
    if ($HadOld) {
      Rename-Item -LiteralPath $ExtDir -NewName ([IO.Path]::GetFileName($BackupDir))
    }
    try {
      New-Item -ItemType Directory -Path $ExtDir -Force | Out-Null
      Copy-Item -Path (Join-Path $SourceExtDir '*') -Destination $ExtDir -Recurse -Force
      $null = Assert-ValidManifest (Join-Path $ExtDir 'manifest.json')
      if ($HadOld -and (Test-Path -LiteralPath $BackupDir)) {
        Remove-Item -LiteralPath $BackupDir -Recurse -Force -ErrorAction SilentlyContinue
      }
    } catch {
      Write-Host 'Có lỗi khi cập nhật — đang khôi phục bản cũ...' -ForegroundColor Red
      if (Test-Path -LiteralPath $ExtDir) {
        Remove-Item -LiteralPath $ExtDir -Recurse -Force -ErrorAction SilentlyContinue
      }
      if ($HadOld -and (Test-Path -LiteralPath $BackupDir)) {
        Rename-Item -LiteralPath $BackupDir -NewName ([IO.Path]::GetFileName($ExtDir))
      }
      throw
    }
  }

  # Refresh offline user guides in parent folder (do NOT overwrite running CapNhat-ECP.bat)
  foreach ($docName in @('HUONG_DAN_CAI_DAT.txt', 'HUONG_DAN_SU_DUNG.html')) {
    $srcDoc = Join-Path $PkgRootDir $docName
    if ((Test-Path -LiteralPath $srcDoc) -and $RootDir -and (Test-Path -LiteralPath $RootDir)) {
      Copy-Item -LiteralPath $srcDoc -Destination (Join-Path $RootDir $docName) -Force
    }
  }

  Write-Host ''
  Write-Host '====================================================================' -ForegroundColor Green
  Write-Host '  CẬP NHẬT THÀNH CÔNG!' -ForegroundColor Green
  Write-Host '====================================================================' -ForegroundColor Green
  Write-Host ("Phiên bản: {0}  ->  v{1}" -f $(if ($LocalVer) { "v$LocalVer" } else { 'Cài mới' }), $ExtractedVer)
  Write-Host 'Toàn bộ cấu hình đơn vị, danh sách nhân sự và API Key AI được giữ nguyên 100%.'
  Write-Host ''
  Write-Host 'Bước cuối cùng để áp dụng bản mới:' -ForegroundColor Yellow
  Write-Host '  1. Mở chrome://extensions (hoặc edge://extensions) trên trình duyệt.'
  Write-Host '  2. Nhấn nút "Tải lại" (biểu tượng mũi tên tròn) ở thẻ Ho-tro-ECP.'
  Write-Host '  3. Quay lại tab ECP và nhấn F5 để làm mới trang.'
  exit 0
} catch {
  Write-Host ''
  Write-Host ("[LỖI] {0}" -f $_.Exception.Message) -ForegroundColor Red
  exit 1
} finally {
  if ($TempDir -and (Test-Path -LiteralPath $TempDir)) {
    Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
  }
}
