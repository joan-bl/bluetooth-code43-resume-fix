# ============================================================
# Install-BluetoothResumeTask.ps1
#
# Instala (o desinstala) la tarea programada que ejecuta
# Fix-BluetoothOnResume.ps1 cada vez que el PC sale de
# suspension o hibernacion.
#
#   - Copia Fix-BluetoothOnResume.ps1 a C:\Scripts\
#   - Crea la tarea "\Bluetooth\Fix Bluetooth On Resume"
#       Disparadores: System / Power-Troubleshooter / ID 1 (reanudacion)
#                     System / BTHUSB / ID 17 (adaptador descargado)
#       Cuenta:     SYSTEM, privilegios mas altos, oculta
#
# Uso (se auto-eleva a administrador si hace falta):
#   Instalar:     clic derecho > "Ejecutar con PowerShell"
#                 o  .\Install-BluetoothResumeTask.ps1
#   Desinstalar:  .\Install-BluetoothResumeTask.ps1 -Uninstall
#   Variante que reinicia SIEMPRE el adaptador al reanudar:
#                 .\Install-BluetoothResumeTask.ps1 -AlwaysRestart
# ============================================================

[CmdletBinding()]
param(
    [switch]$Uninstall,
    [switch]$AlwaysRestart,
    [string]$InstallDir = 'C:\Scripts'
)

$TaskPath   = '\Bluetooth\'
$TaskName   = 'Fix Bluetooth On Resume'
$ScriptName = 'Fix-BluetoothOnResume.ps1'

# ---------- Auto-elevacion ----------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
           ).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    Write-Host 'Se necesitan permisos de administrador. Relanzando elevado...' -ForegroundColor Yellow
    $argList = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-NoExit', '-File', "`"$PSCommandPath`"")
    if ($Uninstall)     { $argList += '-Uninstall' }
    if ($AlwaysRestart) { $argList += '-AlwaysRestart' }
    if ($PSBoundParameters.ContainsKey('InstallDir')) { $argList += @('-InstallDir', "`"$InstallDir`"") }
    Start-Process -FilePath 'powershell.exe' -ArgumentList $argList -Verb RunAs
    exit
}

$ErrorActionPreference = 'Stop'

# ---------- Desinstalar ----------
if ($Uninstall) {
    $t = Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -ErrorAction SilentlyContinue
    if ($t) {
        Unregister-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Confirm:$false
        Write-Host "Tarea '$TaskPath$TaskName' eliminada." -ForegroundColor Green
    } else {
        Write-Host 'La tarea no existia.' -ForegroundColor Yellow
    }
    Write-Host "El script y los logs en $InstallDir se han dejado en su sitio (borralos a mano si quieres)."
    return
}

# ---------- Copiar script ----------
$source = Join-Path $PSScriptRoot $ScriptName
if (-not (Test-Path $source)) { throw "No se encuentra $source" }

if (-not (Test-Path $InstallDir)) { New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null }
$target = Join-Path $InstallDir $ScriptName
Copy-Item -Path $source -Destination $target -Force
Write-Host "Script copiado a $target" -ForegroundColor Green

# Solo administradores/SYSTEM pueden modificar el script que corre como SYSTEM
try {
    & icacls.exe $InstallDir /inheritance:r /grant:r '*S-1-5-18:(OI)(CI)F' '*S-1-5-32-544:(OI)(CI)F' '*S-1-5-32-545:(OI)(CI)RX' | Out-Null
} catch {
    Write-Host "Aviso: no se pudieron ajustar permisos de $InstallDir ($($_.Exception.Message))" -ForegroundColor Yellow
}

# ---------- Definicion de la tarea (XML) ----------
$scriptArgs = "-NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File &quot;$target&quot;"
if ($AlwaysRestart) { $scriptArgs += ' -AlwaysRestart' }

$author = "$env:USERDOMAIN\$env:USERNAME"
$xml = @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.4" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Author>$author</Author>
    <Description>Reinicia el adaptador Bluetooth Intel AX210 al salir de suspension/hibernacion si falla (Codigo 43 o adaptador desaparecido). Log: $InstallDir\Logs\BluetoothResumeFix.log</Description>
  </RegistrationInfo>
  <Triggers>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='Microsoft-Windows-Power-Troubleshooter'] and EventID=1]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>&lt;QueryList&gt;&lt;Query Id="0" Path="System"&gt;&lt;Select Path="System"&gt;*[System[Provider[@Name='BTHUSB'] and EventID=17]]&lt;/Select&gt;&lt;/Query&gt;&lt;/QueryList&gt;</Subscription>
    </EventTrigger>
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>S-1-5-18</UserId>
      <RunLevel>HighestAvailable</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>true</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <IdleSettings>
      <StopOnIdleEnd>false</StopOnIdleEnd>
      <RestartOnIdle>false</RestartOnIdle>
    </IdleSettings>
    <AllowStartOnDemand>true</AllowStartOnDemand>
    <Enabled>true</Enabled>
    <Hidden>false</Hidden>
    <RunOnlyIfIdle>false</RunOnlyIfIdle>
    <WakeToRun>false</WakeToRun>
    <ExecutionTimeLimit>PT10M</ExecutionTimeLimit>
    <Priority>7</Priority>
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>powershell.exe</Command>
      <Arguments>$scriptArgs</Arguments>
    </Exec>
  </Actions>
</Task>
"@

Register-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName -Xml $xml -Force | Out-Null
Write-Host "Tarea '$TaskPath$TaskName' registrada." -ForegroundColor Green

# ---------- Prueba ----------
Write-Host ''
Write-Host 'Lanzando una ejecucion de prueba de la tarea (tarda ~2-3 min: vigila el Bluetooth un rato)...'
Start-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName
Start-Sleep -Seconds 2
$deadline = (Get-Date).AddSeconds(240)
while ((Get-ScheduledTask -TaskPath $TaskPath -TaskName $TaskName).State -eq 'Running' -and (Get-Date) -lt $deadline) {
    Start-Sleep -Seconds 2
}
$info = Get-ScheduledTaskInfo -TaskPath $TaskPath -TaskName $TaskName
Write-Host "Ultimo resultado: $($info.LastTaskResult) (0 = OK)"

$log = Join-Path $InstallDir 'Logs\BluetoothResumeFix.log'
if (Test-Path $log) {
    Write-Host ''
    Write-Host "Ultimas lineas de $log :" -ForegroundColor Cyan
    Get-Content $log -Tail 8 | ForEach-Object { Write-Host "  $_" }
}

Write-Host ''
Write-Host 'Listo. A partir de ahora la tarea se ejecutara sola en cada reanudacion.' -ForegroundColor Green
