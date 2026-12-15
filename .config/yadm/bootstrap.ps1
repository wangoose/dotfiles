# yadm bootstrap (Windows): Sublime Text 4 사용자 설정을 저장소 원본에 연결한다.
#
# 실행: powershell -ExecutionPolicy Bypass -File "$HOME\.config\yadm\bootstrap.ps1"
# 원본: ~\.config\sublime-text\Packages\User\
# 대상: %APPDATA%\Sublime Text\Packages\User\ (파일 단위 심볼릭 링크)
#
# - 링크 권한을 먼저 시험한다. 권한이 없으면 아무것도 바꾸지 않고 실패 코드로 끝난다.
# - 기존 파일은 지우지 않고 %LOCALAPPDATA%\dotfiles-bootstrap\backup\ 아래로 옮긴다.
# - 여러 번 실행해도 결과가 같다. 이미 링크된 파일은 건드리지 않고 새 백업도 만들지 않는다.
# - 링크는 cmd의 mklink로 만든다. Windows PowerShell 5.1의 New-Item은 개발자 모드의
#   비관리자 링크 권한을 쓰지 않기 때문이다.
# - Windows PowerShell 5.1이 한글을 읽도록 이 파일은 UTF-8 BOM으로 저장한다.

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2

$SrcDir = Join-Path $HOME '.config\sublime-text\Packages\User'
$DestDir = Join-Path $env:APPDATA 'Sublime Text\Packages\User'
$BackupRoot = Join-Path $env:LOCALAPPDATA 'dotfiles-bootstrap\backup'
$Files = @(
    'Package Control.sublime-settings',
    'Preferences.sublime-settings',
    'Pretty JSON.sublime-settings'
)

function Write-Log([string]$Message) {
    Write-Host "sublime: $Message"
}

function Exit-WithError([string]$Message) {
    Write-Host "sublime: 오류: $Message" -ForegroundColor Red
    exit 1
}

# 끊어진 링크도 찾도록 Test-Path 대신 Get-Item을 쓴다.
function Get-Entry([string]$Path) {
    return Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
}

function Test-Linked([string]$Dest, [string]$Src) {
    $item = Get-Entry $Dest
    if ($null -eq $item -or $item.LinkType -ne 'SymbolicLink') { return $false }
    return ([string](@($item.Target)[0])) -ieq $Src
}

# 성공하면 $null, 실패하면 mklink의 출력을 돌려준다.
function New-FileLink([string]$Path, [string]$Target) {
    $ErrorActionPreference = 'Continue'
    $output = & cmd.exe /d /c mklink $Path $Target 2>&1
    if ($LASTEXITCODE -eq 0) { return $null }
    return (($output | Out-String).Trim())
}

# 기존 백업을 덮어쓰지 않도록 겹치지 않는 백업 폴더 경로를 만든다.
function New-BackupDirPath {
    $base = Join-Path $BackupRoot ('sublime-' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
    $dir = $base
    $n = 2
    while ($null -ne (Get-Entry $dir)) {
        $dir = "$base-$n"
        $n++
    }
    return $dir
}

# 1. 원본 확인
foreach ($f in $Files) {
    $item = Get-Entry (Join-Path $SrcDir $f)
    if ($null -eq $item -or $item.PSIsContainer -or $item.LinkType) {
        Exit-WithError "원본이 일반 파일로 없다: $(Join-Path $SrcDir $f) (저장소 체크아웃을 확인한다)"
    }
}

# 2. 적용할 파일 고르기
$pending = @($Files | Where-Object { -not (Test-Linked (Join-Path $DestDir $_) (Join-Path $SrcDir $_)) })
if ($pending.Count -eq 0) {
    Write-Log "이미 적용됨: $DestDir"
    exit 0
}

# 3. 링크 권한 시험(실제 대상은 아직 건드리지 않는다)
$probeDir = Join-Path ([IO.Path]::GetTempPath()) ('sublime-link-probe-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $probeDir | Out-Null
try {
    $probeError = New-FileLink (Join-Path $probeDir 'probe') (Join-Path $SrcDir $Files[0])
} finally {
    Remove-Item -LiteralPath $probeDir -Recurse -Force
}
if ($null -ne $probeError) {
    Write-Host "sublime: 심볼릭 링크를 만들 권한이 없다: $probeError" -ForegroundColor Red
    Write-Host 'sublime: 조치: [설정 > 시스템 > 개발자용]에서 개발자 모드를 켜거나, 관리자 PowerShell에서 다시 실행한다.'
    Write-Host 'sublime: 기존 파일은 바꾸지 않았다.'
    exit 1
}

# 4. 백업 후 링크. 실패하면 이번 실행의 변경을 모두 되돌린다.
New-Item -ItemType Directory -Path $DestDir -Force | Out-Null
$backupDir = $null
$moved = New-Object System.Collections.Generic.List[string]
$linked = New-Object System.Collections.Generic.List[string]

function Undo-Changes {
    foreach ($f in $linked) {
        $dest = Join-Path $DestDir $f
        if (Test-Linked $dest (Join-Path $SrcDir $f)) {
            # 파일 심볼릭 링크만 지운다(원본은 그대로 남는다).
            [IO.File]::Delete($dest)
        }
    }
    foreach ($f in $moved) {
        $dest = Join-Path $DestDir $f
        if ($null -eq (Get-Entry $dest)) {
            Move-Item -LiteralPath (Join-Path $backupDir $f) -Destination $dest
        }
    }
    if ($null -ne $backupDir -and @(Get-ChildItem -LiteralPath $backupDir -Force).Count -eq 0) {
        Remove-Item -LiteralPath $backupDir
    }
    Write-Log '이번 실행의 변경을 되돌렸다'
}

try {
    foreach ($f in $pending) {
        $dest = Join-Path $DestDir $f
        if ($null -ne (Get-Entry $dest)) {
            if ($null -eq $backupDir) {
                $backupDir = New-BackupDirPath
                New-Item -ItemType Directory -Path $backupDir | Out-Null
            }
            Move-Item -LiteralPath $dest -Destination (Join-Path $backupDir $f)
            $moved.Add($f)
        }
        $linkError = New-FileLink $dest (Join-Path $SrcDir $f)
        if ($null -ne $linkError) { throw "링크를 만들지 못했다: $dest ($linkError)" }
        $linked.Add($f)
    }
} catch {
    Undo-Changes
    Exit-WithError $_.Exception.Message
}

foreach ($f in $pending) {
    Write-Log "링크함: $(Join-Path $DestDir $f) -> $(Join-Path $SrcDir $f)"
}
if ($null -ne $backupDir) {
    Write-Log "기존 파일 백업 위치: $backupDir"
}
Write-Log 'Sublime이 실행 중이면 변경을 자동으로 다시 읽는다. 반영되지 않으면 Sublime을 다시 시작한다'
