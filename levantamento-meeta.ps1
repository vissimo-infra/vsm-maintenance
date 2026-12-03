# Levantamento Evertrack / Meeta Solutions
# SOMENTE LEITURA: nao desinstala, nao para servicos, nao altera registro.
# A unica escrita e a pasta "levantamento-meeta" na Area de Trabalho, com o relatorio
# e uma copia dos pacotes MSI em cache (para analisar como a senha de desinstalacao funciona).
#
# Como rodar: PowerShell COMO ADMINISTRADOR, numa maquina que ainda tem o Evertrack:
#   powershell -NoProfile -ExecutionPolicy Bypass -File .\levantamento-meeta.ps1

$ErrorActionPreference = 'SilentlyContinue'
$saida = Join-Path ([Environment]::GetFolderPath('Desktop')) 'levantamento-meeta'
New-Item -ItemType Directory -Path $saida -Force | Out-Null
$rel = Join-Path $saida 'levantamento.txt'
Remove-Item $rel -Force
$filtro = 'meeta|msag|mssmag|evertrack'

function Log([string]$t) { Add-Content -Path $rel -Value $t -Encoding UTF8; Write-Host $t }

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
Log ("=== Computador: {0} | Data: {1} | Windows: {2} | Admin: {3}" -f $env:COMPUTERNAME, (Get-Date -Format s), (Get-CimInstance Win32_OperatingSystem).Caption, $admin)
if (-not $admin) { Log "ATENCAO: rode como administrador, senao parte das informacoes nao aparece." }

Log "`n=== PROGRAMAS INSTALADOS (Uninstall) ==="
$chaves = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
          'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
Get-ItemProperty $chaves | Where-Object { "$($_.DisplayName) $($_.Publisher) $($_.PSChildName)" -match $filtro } | ForEach-Object {
    $a = $_
    Log ("--- " + $a.DisplayName)
    'PSChildName', 'DisplayVersion', 'Publisher', 'InstallLocation', 'InstallSource', 'UninstallString',
    'QuietUninstallString', 'WindowsInstaller', 'SystemComponent', 'NoRemove' | ForEach-Object { Log ("    {0}: {1}" -f $_, $a.$_) }
    Log ("    Chave: " + ($a.PSPath -replace '^.*Registry::', ''))
}

Log "`n=== PACOTES MSI EM CACHE (copiados para a pasta de saida) ==="
Get-ChildItem 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Installer\UserData\*\Products\*\InstallProperties' | ForEach-Object {
    $p = Get-ItemProperty $_.PSPath
    if ("$($p.DisplayName) $($p.Publisher)" -match $filtro) {
        Log ("--- {0} {1} | LocalPackage: {2}" -f $p.DisplayName, $p.DisplayVersion, $p.LocalPackage)
        if ($p.LocalPackage -and (Test-Path $p.LocalPackage)) {
            $nome = "{0}_{1}.msi" -f ($p.DisplayName -replace '[^\w\.-]', '_'), $p.DisplayVersion
            Copy-Item $p.LocalPackage (Join-Path $saida $nome) -Force
            Log ("    copiado como $nome")
        }
    }
}

Log "`n=== EXEMSI (wrapper do MeetaInstaller) ==="
Get-ChildItem 'HKLM:\SOFTWARE\EXEMSI.COM\MSI Wrapper\Installed', 'HKLM:\SOFTWARE\WOW6432Node\EXEMSI.COM\MSI Wrapper\Installed' | ForEach-Object {
    Log ("--- " + $_.PSChildName)
    $v = Get-ItemProperty $_.PSPath
    'Date', 'Time', 'WRAPPED_ARGUMENTS' | ForEach-Object { Log ("    {0}: {1}" -f $_, $v.$_) }
}

Log "`n=== TAREFAS AGENDADAS ==="
Get-ScheduledTask | Where-Object {
    "$($_.TaskName) $($_.TaskPath) $($_.Description) $(($_.Actions | ForEach-Object { $_.Execute }) -join ' ')" -match "$filtro|Instalador Meeta"
} | ForEach-Object {
    Log ("--- {0}{1} | Estado: {2} | Usuario: {3} | Descricao: {4}" -f $_.TaskPath, $_.TaskName, $_.State, $_.Principal.UserId, $_.Description)
    $_.Actions | ForEach-Object { Log ("    Acao: {0} {1} (pasta {2})" -f $_.Execute, $_.Arguments, $_.WorkingDirectory) }
}

Log "`n=== SERVICOS ==="
Get-CimInstance Win32_Service | Where-Object { "$($_.Name) $($_.DisplayName) $($_.PathName)" -match $filtro } | ForEach-Object {
    Log ("--- {0} ({1}) | Estado: {2} | Inicio: {3}" -f $_.Name, $_.DisplayName, $_.State, $_.StartMode)
    Log ("    {0}" -f $_.PathName)
}

Log "`n=== PROCESSOS ==="
Get-CimInstance Win32_Process | Where-Object { "$($_.Name) $($_.ExecutablePath)" -match $filtro } | ForEach-Object {
    Log ("--- {0} | PID {1} | {2}" -f $_.Name, $_.ProcessId, $_.ExecutablePath)
}

Log "`n=== PASTAS ==="
$raizes = @($env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramData, "$env:SystemDrive\")
foreach ($r in $raizes) {
    Get-ChildItem $r -Directory | Where-Object Name -match $filtro | ForEach-Object {
        Log ("--- " + $_.FullName)
        Get-ChildItem $_.FullName -Recurse -File | Select-Object -First 80 | ForEach-Object {
            Log ("    {0} ({1} KB)" -f $_.FullName, [math]::Round($_.Length / 1KB))
        }
    }
}

Log "`n=== CONFIGURACAO DO MEETAINSTALLER (.ini, sem a licenca) ==="
foreach ($r in $raizes[0..2]) {
    Get-ChildItem $r -Filter 'MeetaInstaller.ini' -Recurse -Depth 3 -File | ForEach-Object {
        Log ("--- " + $_.FullName)
        Get-Content $_.FullName | ForEach-Object { Log ("    " + $_) }
    }
}

Log "`nFim. Mande o arquivo levantamento.txt e os .msi desta pasta: $saida"
