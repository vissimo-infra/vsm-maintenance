<#
  Chamado pelo MSI "Remover Evertrack" (como SYSTEM). Nao remove nada: so agenda o removedor
  para rodar como SYSTEM um minuto depois e a cada inicializacao, ate concluir. Assim o MSI
  termina na hora e nunca segura o Windows Installer.
  Com -Desinstalar (quando o MSI e removido), apaga a tarefa.
#>
param([string]$Webhook = '', [switch]$Desinstalar)

$pasta = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $env:ProgramData 'RemoverEvertrack'
New-Item -ItemType Directory -Path $log -Force | Out-Null
Start-Transcript -Path (Join-Path $log 'agendamento.log') -Append | Out-Null

if ($Desinstalar) {
    Unregister-ScheduledTask -TaskName 'RemoverEvertrack' -TaskPath '\Vissimo\' -Confirm:$false -ErrorAction SilentlyContinue
    Stop-Transcript | Out-Null
    exit 0
}

$arg = '-NoProfile -ExecutionPolicy Bypass -File "{0}" -Agendado' -f (Join-Path $pasta 'remover-evertrack.ps1')
if ($Webhook -match '^https://') { $arg += ' -WebhookUrl "{0}"' -f $Webhook }

$acao = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arg
$gatilhos = @(
    (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1)),
    (New-ScheduledTaskTrigger -AtStartup)
)
$conta = New-ScheduledTaskPrincipal -UserId 'NT AUTHORITY\SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$config = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable `
    -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew

Register-ScheduledTask -TaskName 'RemoverEvertrack' -TaskPath '\Vissimo\' -Action $acao -Trigger $gatilhos `
    -Principal $conta -Settings $config -Description 'Remove o Evertrack/Meeta e se apaga ao concluir' -Force | Out-Null
"Tarefa agendada criada: $(Get-Date -Format s)"
if ($Webhook -match '^https://') {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $usuario = (Get-CimInstance Win32_ComputerSystem).UserName
        $corpo = [Text.Encoding]::UTF8.GetBytes((@{ computador = $env:COMPUTERNAME; usuario = "$usuario"; resultado = 'AGENDADO'; versao = '1.2.1' } | ConvertTo-Json -Compress))
        Invoke-RestMethod -Uri $Webhook -Method Post -Body $corpo -ContentType 'application/json; charset=utf-8' -TimeoutSec 30 | Out-Null
    } catch { "Aviso: nao foi possivel avisar a planilha: $($_.Exception.Message)" }
}
Stop-Transcript | Out-Null
exit 0
