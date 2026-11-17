# ============================================================
# Fix-BluetoothOnResume.ps1
# Probado con: Intel Wireless Bluetooth (Intel AX210, USB VID_8087/PID_0032)
#
# Proposito: reiniciar automaticamente el adaptador Bluetooth al
#            salir de suspension/hibernacion para evitar el Codigo 43.
#            Automatiza el "deshabilitar / habilitar" que se hace a
#            mano en el Administrador de dispositivos.
#
# Uso:       lo registra Install-BluetoothResumeTask.ps1 como tarea
#            programada (cuenta SYSTEM) disparada por el evento
#            System / Power-Troubleshooter / ID 1 (reanudacion).
#
# Prueba manual (PowerShell como administrador):
#            .\Fix-BluetoothOnResume.ps1 -InitialDelaySeconds 0
#            .\Fix-BluetoothOnResume.ps1 -InitialDelaySeconds 0 -AlwaysRestart
#
# Log:       C:\Scripts\Logs\BluetoothResumeFix.log
# ============================================================

[CmdletBinding()]
param(
    # Prefijo del InstanceId del adaptador. Se usa el Id de hardware en vez del
    # nombre porque hay una instancia "fantasma" con el mismo nombre (la del
    # header USB anterior, ...\6&2AF6C4ED&0&1) que no esta presente.
    [string]$InstanceIdPrefix = 'USB\VID_8087&PID_0032\',

    # Segundos de espera tras la reanudacion antes de comprobar nada.
    [int]$InitialDelaySeconds = 10,

    # Tiempo maximo esperando a que el dispositivo se re-enumere tras reanudar.
    [int]$WaitForDeviceSeconds = 60,

    # Reiniciar el adaptador aunque Windows lo reporte como OK.
    # Util si alguna vez el Bluetooth "muere" sin mostrar Codigo 43.
    [switch]$AlwaysRestart,

    [string]$LogFile = 'C:\Scripts\Logs\BluetoothResumeFix.log'
)

$ErrorActionPreference = 'Stop'

# ---------- Log ----------
$logDir = Split-Path -Path $LogFile -Parent
if (-not (Test-Path $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }

# Rotacion simple: si el log pasa de 1 MB se renombra a .old
if ((Test-Path $LogFile) -and ((Get-Item $LogFile).Length -gt 1MB)) {
    Move-Item -Path $LogFile -Destination "$LogFile.old" -Force
}

function Write-Log {
    param([string]$Message)
    $timestamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    "$timestamp - $Message" | Out-File -FilePath $LogFile -Append -Encoding utf8
}

# ---------- Helpers ----------
function Get-BtAdapter {
    # Solo dispositivos presentes (excluye la instancia fantasma)
    Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId.StartsWith($InstanceIdPrefix, [StringComparison]::OrdinalIgnoreCase) } |
        Select-Object -First 1
}

function Get-ProblemCode {
    param([string]$InstanceId)
    try {
        $p = Get-PnpDeviceProperty -InstanceId $InstanceId -KeyName 'DEVPKEY_Device_ProblemCode' -ErrorAction Stop
        if ($null -eq $p.Data) { return 0 } else { return [int]$p.Data }
    } catch { return -1 }
}

function Describe-Device {
    param($Dev)
    $code = Get-ProblemCode -InstanceId $Dev.InstanceId
    "$($Dev.FriendlyName) | Estado: $($Dev.Status) | ProblemCode: $code | $($Dev.InstanceId)"
}

function Test-DeviceHealthy {
    param($Dev)
    ($Dev.Status -eq 'OK') -and ((Get-ProblemCode -InstanceId $Dev.InstanceId) -eq 0)
}

function Restart-BtAdapter {
    param([string]$InstanceId)
    try {
        Disable-PnpDevice -InstanceId $InstanceId -Confirm:$false
        Write-Log 'Dispositivo deshabilitado.'
        Start-Sleep -Seconds 3
        Enable-PnpDevice -InstanceId $InstanceId -Confirm:$false
        Write-Log 'Dispositivo habilitado.'
        return
    } catch {
        Write-Log "AVISO: Disable/Enable fallo ($($_.Exception.Message)). Probando pnputil /restart-device..."
    }

    # Si el disable dejo el dispositivo deshabilitado, asegurarse de habilitarlo
    try { Enable-PnpDevice -InstanceId $InstanceId -Confirm:$false -ErrorAction SilentlyContinue } catch { }

    $out = & pnputil.exe /restart-device "$InstanceId" 2>&1
    Write-Log "pnputil (exit $LASTEXITCODE): $($out -join ' ')"
}

# ---------- Main ----------
try {
    Write-Log "=== Script iniciado (usuario: $env:USERNAME, AlwaysRestart: $AlwaysRestart) ==="

    if ($InitialDelaySeconds -gt 0) {
        Write-Log "Esperando $InitialDelaySeconds s tras la reanudacion..."
        Start-Sleep -Seconds $InitialDelaySeconds
    }

    # Esperar a que el dispositivo aparezca (re-enumeracion USB tras resume)
    $device = Get-BtAdapter
    $deadline = (Get-Date).AddSeconds($WaitForDeviceSeconds)
    while ($null -eq $device -and (Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $device = Get-BtAdapter
    }

    if ($null -eq $device) {
        Write-Log "ERROR: no se encontro ningun dispositivo presente con InstanceId '$InstanceIdPrefix*'."
        Write-Log 'Intentando re-escanear el hardware (pnputil /scan-devices)...'
        $out = & pnputil.exe /scan-devices 2>&1
        Write-Log "pnputil: $($out -join ' ')"
        exit 1
    }

    Write-Log "Encontrado: $(Describe-Device $device)"

    $healthy = Test-DeviceHealthy $device
    if ($healthy -and -not $AlwaysRestart) {
        Write-Log 'Bluetooth OK. No se requiere accion.'
        Write-Log '=== Script finalizado ==='
        exit 0
    }

    if ($healthy) {
        Write-Log 'Bluetooth reporta OK, pero AlwaysRestart activo. Reiniciando...'
    } else {
        Write-Log 'Bluetooth con error. Reiniciando el adaptador...'
    }

    # Hasta 2 intentos de reinicio
    $fixed = $false
    for ($attempt = 1; $attempt -le 2 -and -not $fixed; $attempt++) {
        Write-Log "Intento $attempt..."
        Restart-BtAdapter -InstanceId $device.InstanceId

        # Verificar durante hasta 15 s
        $verifyDeadline = (Get-Date).AddSeconds(15)
        do {
            Start-Sleep -Seconds 3
            $after = Get-BtAdapter
            if ($after -and (Test-DeviceHealthy $after)) { $fixed = $true }
        } while (-not $fixed -and (Get-Date) -lt $verifyDeadline)

        if ($after) { Write-Log "Tras intento ${attempt}: $(Describe-Device $after)" }
        if ($after) { $device = $after }
    }

    if ($fixed) {
        Write-Log 'Bluetooth restaurado correctamente.'
        Write-Log '=== Script finalizado ==='
        exit 0
    } else {
        Write-Log 'AVISO: el Bluetooth sigue con error tras 2 intentos.'
        Write-Log '=== Script finalizado ==='
        exit 2
    }
}
catch {
    Write-Log "ERROR inesperado: $($_.Exception.Message)"
    exit 1
}
