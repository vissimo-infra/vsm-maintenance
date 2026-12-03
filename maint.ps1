<#
  VSM Maintenance 1.4.0 - remove o software da Meeta Solutions (MeetaInstaller, msag, mssmag, ScreenMonitor)

  O que faz, nesta ordem:
    1. Desativa as tarefas agendadas da Meeta (para nada se reinstalar no meio do caminho)
    2. Encerra processos da Meeta, inclusive instaladores travados que seguram o Windows Installer
    3. Para e desativa o servico MeetaService
    4. Roda os desinstaladores oficiais em modo silencioso: MeetaInstaller primeiro, depois msag e mssmag
    5. Remove o que sobrar: tarefas, servico, pastas, atalhos, chaves de registro, regras de firewall,
       exclusoes do Defender e registros do MSI do MeetaInstaller
    6. Confere se sobrou algo, grava o resultado e (se configurado) envia para a planilha de acompanhamento

  NAO mexe em nada fora da Meeta. Em especial, nao apaga query.exe, Query.dll e HOSTNAME.exe da System32,
  que o instalador copiou mas sao arquivos do proprio Windows.

  Uso (PowerShell como administrador ou como SYSTEM):
    Simulacao, nao altera nada:  powershell -NoProfile -ExecutionPolicy Bypass -File .\maint.ps1 -Simular
    Remocao de verdade:          powershell -NoProfile -ExecutionPolicy Bypass -File .\maint.ps1
#>
param(
    [switch]$Simular,
    [string]$WebhookUrl = '',
    [switch]$Agendado     # rodando pela tarefa agendada do MSI removedor
)

$Versao = '1.4.0'
$ErrorActionPreference = 'Continue'
$PastaLog = Join-Path $env:ProgramData 'VSM\Maint'   # pasta trancada (SYSTEM e Administradores)
New-Item -ItemType Directory -Path $PastaLog -Force | Out-Null
$ArquivoLog = Join-Path $PastaLog ('remocao_{0}.log' -f (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
$Inicio = Get-Date

function Log([string]$texto) {
    $linha = '{0}  {1}' -f (Get-Date -Format 'HH:mm:ss'), $texto
    Add-Content -Path $ArquivoLog -Value $linha -Encoding UTF8
    Write-Host $linha
}

function Acao([string]$descricao, [scriptblock]$bloco) {
    if ($Simular) { Log "[SIMULACAO] $descricao"; return }
    try { & $bloco; Log "[OK] $descricao" }
    catch { Log "[FALHA] $descricao -> $($_.Exception.Message)" }
}

# ---------------------------------------------------------------- identificacao

$NomesProcessos = '^(MeetaInstaller|msag|mssmag|ScreenMonitor|Evertrack|smpti|vmwd|TaskScheduler|CreateLicenseFile|PrepareToInstall)'
$PastasMeeta = @(
    "$env:ProgramFiles\MeetaInstaller", "$env:ProgramFiles\Meeta",
    "${env:ProgramFiles(x86)}\MeetaInstaller", "${env:ProgramFiles(x86)}\Meeta",
    "$env:ProgramData\Meeta"
)
$AtalhosMeeta = @(
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\msag",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\mssmag",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\ScreenMonitor",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Evertrack",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\MeetaInstaller",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\msag.lnk",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\msag.pif",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\mssmag.lnk",
    "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Startup\ScreenMonitor.lnk"
)
$ChavesRegistro = @(
    'HKLM:\SOFTWARE\Meeta', 'HKLM:\SOFTWARE\WOW6432Node\Meeta',
    'HKLM:\SOFTWARE\EXEMSI.COM\MSI Wrapper\Installed\{3C032C1A-9B15-478A-857F-3BD493D16718}',
    'HKLM:\SOFTWARE\WOW6432Node\EXEMSI.COM\MSI Wrapper\Installed\{3C032C1A-9B15-478A-857F-3BD493D16718}'
)

function Enviar-Status($dados) {
    if (-not $WebhookUrl -or $Simular) { return }
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $corpo = [Text.Encoding]::UTF8.GetBytes(($dados | ConvertTo-Json -Compress))
        Invoke-RestMethod -Uri $WebhookUrl -Method Post -Body $corpo -ContentType 'application/json; charset=utf-8' -TimeoutSec 30 | Out-Null
        Log "Status '$($dados.resultado)' enviado para a planilha de acompanhamento"
    } catch { Log "[AVISO] Nao foi possivel enviar o status: $($_.Exception.Message)" }
}

function Get-AppsMeeta {
    $chaves = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
              'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*'
    $apps = Get-ItemProperty $chaves -ErrorAction SilentlyContinue | Where-Object {
        $_.Publisher -like '*Meeta*' -or $_.DisplayName -eq 'MeetaInstaller' -or
        $_.PSChildName -like '*3C032C1A-9B15-478A-857F-3BD493D16718*'
    }
    # MeetaInstaller sempre primeiro (e quem reinstala os outros), depois msag, depois o resto
    $apps | Sort-Object @{ Expression = {
        if ($_.DisplayName -like 'MeetaInstaller*') { 0 } elseif ($_.DisplayName -like 'msag*') { 1 } else { 2 } } }
}

function Get-TarefasMeeta {
    Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
        $_.Description -like '*Instalador Meeta*' -or $_.TaskPath -like '\Meeta\*' -or
        (($_.Actions | ForEach-Object { $_.Execute }) -join ' ') -match '\\Meeta(Installer)?\\'
    }
}

function Get-ProcessosMeeta {
    Get-CimInstance Win32_Process | Where-Object {
        $_.ProcessId -ne $PID -and "$($_.CommandLine)" -notmatch 'maint\.ps1|remover-evertrack' -and (
            $_.Name -match $NomesProcessos -or "$($_.ExecutablePath)" -match '\\Meeta(Installer)?\\')
    }
}

function Aguardar-WindowsInstaller([int]$segundos = 300) {
    $limite = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $limite) {
        $m = $null
        if (-not [System.Threading.Mutex]::TryOpenExisting('Global\_MSIExecute', [ref]$m)) { return $true }
        $m.Dispose()
        Start-Sleep -Seconds 5
    }
    return $false
}

function Aguardar-Desinstalacao($app, [int]$segundos = 300) {
    $limite = (Get-Date).AddSeconds($segundos)
    while ((Get-Date) -lt $limite) {
        Start-Sleep -Seconds 3
        $ainda = Test-Path $app.PSPath
        $rodando = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Name -like '_iu*' -or $_.Name -eq 'unins000' }
        if (-not $ainda -and -not $rodando) { return $true }
    }
    return -not (Test-Path $app.PSPath)
}

# ---------------------------------------------------------------- inicio

$usuario = (Get-CimInstance Win32_ComputerSystem).UserName
Log "=== VSM Maintenance $Versao | $env:COMPUTERNAME | usuario logado: $usuario | executado como: $([Security.Principal.WindowsIdentity]::GetCurrent().Name)"
if ($Simular) { Log '=== MODO SIMULACAO: nada sera alterado ===' }
Enviar-Status ([ordered]@{ computador = $env:COMPUTERNAME; usuario = "$usuario"; resultado = 'INICIADO'; inicio = $Inicio.ToString('s'); versao = $Versao })

$antes = @(Get-AppsMeeta)
if ($antes.Count -eq 0 -and -not (Get-TarefasMeeta) -and -not (Get-Service MeetaService -ErrorAction SilentlyContinue) -and
    -not ($PastasMeeta | Where-Object { Test-Path $_ })) {
    Log 'Nada da Meeta encontrado neste computador.'
}
foreach ($a in $antes) { Log ("Encontrado: {0} {1} ({2})" -f $a.DisplayName, $a.DisplayVersion, $a.PSChildName) }

# 1. Tarefas agendadas: desativar primeiro, para nada se reinstalar durante a remocao
foreach ($t in Get-TarefasMeeta) {
    Acao "Desativar tarefa $($t.TaskPath)$($t.TaskName)" {
        Stop-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction SilentlyContinue
        try { Disable-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -ErrorAction Stop | Out-Null }
        catch {
            # Algumas tarefas da Meeta so aceitam alteracao pelo SYSTEM; como administrador, tenta remover direto
            Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop
        }
    }
}

# 2. Servico: mesmo comando que o desinstalador oficial usa (controle 128), depois parar e desativar
if (Get-Service MeetaService -ErrorAction SilentlyContinue) {
    Acao 'Parar e desativar o servico MeetaService' {
        & sc.exe control MeetaService 128 | Out-Null
        Start-Sleep -Seconds 2
        & sc.exe config MeetaService start= disabled | Out-Null
        Stop-Service MeetaService -Force -ErrorAction SilentlyContinue
    }
}

# 3. Processos da Meeta, inclusive instaladores travados que seguram o Windows Installer
foreach ($p in Get-ProcessosMeeta) {
    Acao "Encerrar processo $($p.Name) (PID $($p.ProcessId))" { Stop-Process -Id $p.ProcessId -Force -ErrorAction Stop }
}

# 4. Desinstaladores oficiais
foreach ($app in Get-AppsMeeta) {
    $nome = "$($app.DisplayName) $($app.DisplayVersion)"
    if ($app.WindowsInstaller -eq 1 -or $app.PSChildName -match '^\{[0-9A-F-]{36}\}$') {
        Acao "Desinstalar MSI $nome" {
            if (-not (Aguardar-WindowsInstaller 300)) { throw 'Windows Installer ocupado por mais de 5 minutos' }
            $logMsi = Join-Path $PastaLog ("msi_{0}.log" -f $app.PSChildName)
            $p = Start-Process msiexec.exe -ArgumentList "/x $($app.PSChildName) /qn /norestart /l*v `"$logMsi`"" -Wait -PassThru
            if ($p.ExitCode -notin 0, 1605, 1614, 3010) { throw "msiexec retornou $($p.ExitCode)" }
        }
        continue
    }
    $exe = ("$($app.UninstallString)" -replace '"', '').Trim()
    if (-not $exe -or -not (Test-Path $exe)) { Log "[AVISO] Desinstalador de $nome nao encontrado; sera limpo no passo 5"; continue }
    Acao "Desinstalar $nome" {
        $logIs = Join-Path $PastaLog ("unins_{0}.log" -f ($app.DisplayName -replace '[^\w]', '_'))
        Start-Process $exe -ArgumentList "/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /LOG=`"$logIs`"" | Out-Null
        if (-not (Aguardar-Desinstalacao $app 300)) { throw 'desinstalador nao terminou em 5 minutos' }
    }
    Get-ProcessosMeeta | ForEach-Object { if (-not $Simular) { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue } }
}

# 5. Limpeza do que sobrou
foreach ($t in Get-TarefasMeeta) {
    Acao "Remover tarefa $($t.TaskPath)$($t.TaskName)" {
        Unregister-ScheduledTask -TaskName $t.TaskName -TaskPath $t.TaskPath -Confirm:$false -ErrorAction Stop
    }
}
Acao 'Remover pasta de tarefas \Meeta' {
    $s = New-Object -ComObject Schedule.Service; $s.Connect()
    try { $raiz = $s.GetFolder('\Meeta') } catch { return }
    foreach ($sub in @($raiz.GetFolders(0))) { if ($sub.GetTasks(1).Count -eq 0) { $raiz.DeleteFolder($sub.Name, 0) } }
    if ($raiz.GetTasks(1).Count -eq 0 -and $raiz.GetFolders(0).Count -eq 0) { $s.GetFolder('\').DeleteFolder('Meeta', 0) }
}
if (Get-Service MeetaService -ErrorAction SilentlyContinue) {
    Acao 'Excluir servico MeetaService' {
        Stop-Service MeetaService -Force -ErrorAction SilentlyContinue
        Get-ProcessosMeeta | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        & sc.exe delete MeetaService | Out-Null
    }
}
foreach ($c in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run')) {
    $vals = Get-ItemProperty $c -ErrorAction SilentlyContinue
    if ($vals) {
        $vals.PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' -and "$($_.Value)" -match '\\Meeta(Installer)?\\' } | ForEach-Object {
            $n = $_.Name
            Acao "Remover inicializacao automatica '$n'" { Remove-ItemProperty -Path $c -Name $n -ErrorAction Stop }
        }
    }
}
foreach ($p in ($PastasMeeta + $AtalhosMeeta) | Where-Object { $_ -and (Test-Path $_) }) {
    Acao "Apagar $p" {
        & takeown.exe /F "$p" /R /D Y 2>&1 | Out-Null
        & icacls.exe "$p" /grant *S-1-5-32-544:F /T /C /Q 2>&1 | Out-Null
        Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop
    }
}
foreach ($k in $ChavesRegistro | Where-Object { Test-Path $_ }) {
    Acao "Remover registro $k" { Remove-Item -Path $k -Recurse -Force -ErrorAction Stop }
}
foreach ($app in Get-AppsMeeta) {
    # Entradas que continuam em "Programas instalados" mas cujos arquivos ja nao existem
    $exe = ("$($app.UninstallString)" -replace '"', '').Trim()
    $orfa = ($app.WindowsInstaller -ne 1) -and (-not $exe -or -not (Test-Path $exe))
    if ($orfa) { Acao "Remover entrada orfa '$($app.DisplayName)'" { Remove-Item -Path $app.PSPath -Recurse -Force -ErrorAction Stop } }
}
Get-NetFirewallRule -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match 'meeta|msag|mssmag|evertrack|screenmonitor' } | ForEach-Object {
    $r = $_
    Acao "Remover regra de firewall '$($r.DisplayName)'" { Remove-NetFirewallRule -Name $r.Name -ErrorAction Stop }
}
$mp = Get-MpPreference -ErrorAction SilentlyContinue
if ($mp) {
    @($mp.ExclusionPath) + @($mp.ExclusionProcess) | Where-Object { $_ -match 'meeta|msag|mssmag|evertrack|screenmonitor' } | ForEach-Object {
        $e = $_
        Acao "Remover exclusao do Defender '$e'" {
            Remove-MpPreference -ExclusionPath $e -ErrorAction SilentlyContinue
            Remove-MpPreference -ExclusionProcess $e -ErrorAction SilentlyContinue
        }
    }
}

# 6. Conferencia final
$restantes = @()
$restantes += Get-AppsMeeta | ForEach-Object { "programa: $($_.DisplayName)" }
$restantes += Get-TarefasMeeta | ForEach-Object { "tarefa: $($_.TaskPath)$($_.TaskName)" }
$restantes += Get-ProcessosMeeta | ForEach-Object { "processo: $($_.Name)" }
if (Get-Service MeetaService -ErrorAction SilentlyContinue) { $restantes += 'servico: MeetaService' }
$restantes += ($PastasMeeta + $AtalhosMeeta) | Where-Object { $_ -and (Test-Path $_) } | ForEach-Object { "arquivo: $_" }
$restantes += $ChavesRegistro | Where-Object { Test-Path $_ } | ForEach-Object { "registro: $_" }

if ($Simular) { $resultado = 'SIMULACAO' }
elseif ($antes.Count -eq 0 -and $restantes.Count -eq 0) { $resultado = 'JA_LIMPO' }
elseif ($restantes.Count -eq 0) { $resultado = 'REMOVIDO' }
else { $resultado = 'PARCIAL' }

Log "=== RESULTADO: $resultado"
$restantes | ForEach-Object { Log "    restou -> $_" }

$relatorio = [ordered]@{
    computador = $env:COMPUTERNAME
    usuario    = "$usuario"
    resultado  = $resultado
    encontrado = ($antes | ForEach-Object { "$($_.DisplayName) $($_.DisplayVersion)" }) -join '; '
    restantes  = $restantes -join '; '
    inicio     = $Inicio.ToString('s')
    fim        = (Get-Date).ToString('s')
    versao     = $Versao
}
$relatorio | ConvertTo-Json | Set-Content (Join-Path $PastaLog 'resultado.json') -Encoding UTF8

Enviar-Status $relatorio

# Pela tarefa agendada: se terminou bem, se autodestroi (tarefa, scripts e logs).
# Se ficou PARCIAL, mantem os logs na pasta trancada e tenta de novo no proximo boot.
if ($Agendado -and $resultado -ne 'PARCIAL') {
    # tarefas: a atual e a das versoes antigas (\Vissimo\RemoverEvertrack)
    Unregister-ScheduledTask -TaskName 'Maint' -TaskPath '\VSM\' -Confirm:$false -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName 'RemoverEvertrack' -TaskPath '\Vissimo\' -Confirm:$false -ErrorAction SilentlyContinue
    try {   # pastas do Agendador que ficaram vazias
        $agenda = New-Object -ComObject Schedule.Service; $agenda.Connect()
        $raiz = $agenda.GetFolder('\')
        foreach ($nome in 'VSM', 'Vissimo') {
            try { $f = $raiz.GetFolder("\$nome"); if (@($f.GetTasks(1)).Count -eq 0 -and @($f.GetFolders(0)).Count -eq 0) { $raiz.DeleteFolder($nome, 0) } } catch { }
        }
    } catch { }
    # arquivos: scripts, logs e restos das versoes antigas
    $pastaScripts = Split-Path -Parent $MyInvocation.MyCommand.Path
    $apagar = @($pastaScripts, $PastaLog,
        (Join-Path $env:ProgramData 'RemoverEvertrack'),
        (Join-Path $env:ProgramData 'Vissimo\RemoverEvertrack'),
        (Join-Path $env:ProgramFiles 'Vissimo\RemoverEvertrack')) | Select-Object -Unique
    foreach ($p in $apagar) { if ($p -and (Test-Path $p)) { Remove-Item $p -Recurse -Force -ErrorAction SilentlyContinue } }
    foreach ($p in (Join-Path $env:ProgramData 'VSM'), (Join-Path $env:ProgramData 'Vissimo'), (Join-Path $env:ProgramFiles 'Vissimo')) {
        if ((Test-Path $p) -and -not (Get-ChildItem $p -Force -ErrorAction SilentlyContinue)) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
    }
    exit 0
}

Log "Log completo: $ArquivoLog"
if ($resultado -eq 'PARCIAL') { exit 1 } else { exit 0 }
