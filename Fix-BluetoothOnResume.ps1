# ============================================================
# Fix-BluetoothOnResume.ps1
# Probado con: Intel Wireless Bluetooth (Intel AX210, USB VID_8087/PID_0032)
#
# Proposito: reparar automaticamente el adaptador Bluetooth al salir de
#            suspension/hibernacion. Cubre dos formas de fallo:
#
#   A) El adaptador aparece con Codigo 43.
#      -> se deshabilita y se vuelve a habilitar (lo que se hace a mano).
#
#   B) El adaptador "desaparece": el driver se descarga (evento BTHUSB 17)
#      y en su lugar sale "Dispositivo USB desconocido (Error de solicitud
#      de descriptor de dispositivo)", USB\VID_0000&PID_0002\...
#      -> se reinicia el concentrador USB al que va conectado.
#
#   El fallo no siempre aparece nada mas despertar: a veces llega 20-30 s
#   despues. Por eso el script vigila durante un rato (MonitorSeconds) en
#   vez de mirar una sola vez.
#
# Uso:       lo registra Install-BluetoothResumeTask.ps1 como tarea
#            programada (cuenta SYSTEM) disparada por:
#              - System / Power-Troubleshooter / ID 1 (reanudacion)
#              - System / BTHUSB / ID 17 (adaptador descargado por error)
#
# Prueba manual (PowerShell como administrador):
#            .\Fix-BluetoothOnResume.ps1 -InitialDelaySeconds 0 -MonitorSeconds 0
#            .\Fix-BluetoothOnResume.ps1 -InitialDelaySeconds 0 -MonitorSeconds 0 -AlwaysRestart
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

    # Durante cuanto tiempo se sigue vigilando el adaptador (el fallo puede
    # aparecer pasados unos segundos de la reanudacion).
    [int]$MonitorSeconds = 120,

    # Cada cuanto se comprueba durante la vigilancia.
    [int]$CheckIntervalSeconds = 3,

    # Si el adaptador no aparece y tampoco hay un "dispositivo desconocido",
    # cuanto se espera antes de darlo por perdido (puede estar re-enumerandose).
    [int]$MissingGraceSeconds = 20,

    # Reiniciar el adaptador aunque Windows lo reporte como OK.
    # Util si alguna vez el Bluetooth "muere" sin mostrar ningun error.
    [switch]$AlwaysRestart,

    [string]$LogFile = 'C:\Scripts\Logs\BluetoothResumeFix.log'
)

$ErrorActionPreference = 'Stop'
$MaxRepairs = 3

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

function Get-AdapterHubs {
    # Concentrador(es) USB al que va conectado el adaptador. Windows guarda el
    # "padre" incluso cuando el adaptador no esta presente, asi que funciona
    # tambien cuando ya ha desaparecido.
    $all = Get-PnpDevice -ErrorAction SilentlyContinue |
        Where-Object { $_.InstanceId.StartsWith($InstanceIdPrefix, [StringComparison]::OrdinalIgnoreCase) }
    # Primero el presente, si lo hay
    $all = @($all | Where-Object { $_.Present }) + @($all | Where-Object { -not $_.Present })
    $hubs = foreach ($d in $all) {
        try {
            $p = (Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName 'DEVPKEY_Device_Parent' -ErrorAction Stop).Data
            if ($p) { $p.ToUpperInvariant() }
        } catch { }
    }
    @($hubs | Select-Object -Unique | Where-Object {
        $h = Get-PnpDevice -InstanceId $_ -ErrorAction SilentlyContinue
        $h -and $h.Present
    })
}

function Get-UnknownChildren {
    # "Dispositivo USB desconocido" colgando de los concentradores del adaptador
    param([string[]]$Hubs)
    foreach ($h in $Hubs) {
        try {
            $kids = (Get-PnpDeviceProperty -InstanceId $h -KeyName 'DEVPKEY_Device_Children' -ErrorAction Stop).Data
        } catch { continue }
        foreach ($k in $kids) {
            if ($k -like 'USB\VID_0000&*') { $k }
        }
    }
}

function Get-BtState {
    # Devuelve: Healthy (bool), Device (o $null), Unknown (lista), Text
    $dev = Get-BtAdapter
    $unknown = @(Get-UnknownChildren -Hubs $script:Hubs)
    if ($dev) {
        $ok = Test-DeviceHealthy $dev
        return [pscustomobject]@{ Healthy = $ok; Device = $dev; Unknown = $unknown; Text = (Describe-Device $dev) }
    }
    $txt = 'Adaptador NO presente'
    if ($unknown.Count) { $txt += " | Dispositivo USB desconocido: $($unknown -join ', ')" }
    [pscustomobject]@{ Healthy = $false; Device = $null; Unknown = $unknown; Text = $txt }
}

function Wait-Healthy {
    param([int]$Seconds)
    $deadline = (Get-Date).AddSeconds($Seconds)
    do {
        Start-Sleep -Seconds 3
        $s = Get-BtState
        if ($s.Healthy) { return $s }
    } while ((Get-Date) -lt $deadline)
    $s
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

function Restart-UsbHub {
    param([string]$HubId, [switch]$Hard)
    if (-not $Hard) {
        $out = & pnputil.exe /restart-device "$HubId" 2>&1
        Write-Log "Reinicio del concentrador $HubId (pnputil, exit $LASTEXITCODE): $(($out | Select-Object -Last 1) -join ' ')"
        return
    }
    try {
        Disable-PnpDevice -InstanceId $HubId -Confirm:$false
        Write-Log "Concentrador $HubId deshabilitado."
        Start-Sleep -Seconds 5
    } catch {
        Write-Log "AVISO: no se pudo deshabilitar el concentrador ($($_.Exception.Message))."
    }
    try {
        Enable-PnpDevice -InstanceId $HubId -Confirm:$false
        Write-Log "Concentrador $HubId habilitado."
    } catch {
        Write-Log "ERROR: no se pudo habilitar el concentrador ($($_.Exception.Message))."
    }
}

function Repair-Bluetooth {
    # Devuelve $true si el Bluetooth queda bien
    param($State)

    # Caso A: el adaptador esta presente pero con error -> deshabilitar/habilitar
    if ($State.Device) {
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            Write-Log "Reinicio del adaptador, intento $attempt..."
            Restart-BtAdapter -InstanceId $State.Device.InstanceId
            $after = Wait-Healthy -Seconds 15
            Write-Log "Tras intento ${attempt}: $($after.Text)"
            if ($after.Healthy) { return $true }
            if (-not $after.Device) { break }   # ha desaparecido: pasar al concentrador
            $State = $after
        }
    }

    # Caso B: el adaptador ha desaparecido (o lo anterior no basto) -> concentrador USB
    if (-not $script:Hubs.Count) {
        Write-Log 'ERROR: no se ha podido averiguar el concentrador USB del adaptador.'
        Write-Log 'Intentando re-escanear el hardware (pnputil /scan-devices)...'
        $out = & pnputil.exe /scan-devices 2>&1
        Write-Log "pnputil: $(($out | Select-Object -Last 1) -join ' ')"
        return (Wait-Healthy -Seconds 15).Healthy
    }

    foreach ($hard in @($false, $true)) {
        foreach ($h in $script:Hubs) { Restart-UsbHub -HubId $h -Hard:$hard }
        $after = Wait-Healthy -Seconds 20
        Write-Log "Tras reiniciar el concentrador: $($after.Text)"
        if ($after.Healthy) { return $true }
    }
    $false
}

# ---------- Main ----------
try {
    Write-Log "=== Script iniciado (usuario: $env:USERNAME, AlwaysRestart: $AlwaysRestart) ==="

    if ($InitialDelaySeconds -gt 0) {
        Write-Log "Esperando $InitialDelaySeconds s tras la reanudacion..."
        Start-Sleep -Seconds $InitialDelaySeconds
    }

    $script:Hubs = @(Get-AdapterHubs)
    if ($script:Hubs.Count) { Write-Log "Concentrador USB del adaptador: $($script:Hubs -join ', ')" }

    $state = Get-BtState
    Write-Log "Estado inicial: $($state.Text)"

    $repairs = 0
    $lastOk = $state.Healthy

    if ($AlwaysRestart -and $state.Healthy) {
        Write-Log 'Bluetooth reporta OK, pero AlwaysRestart activo. Reiniciando...'
        $repairs++
        $lastOk = Repair-Bluetooth -State $state
    }

    # Vigilancia: el fallo puede aparecer pasados unos segundos
    $deadline = (Get-Date).AddSeconds($MonitorSeconds)
    $missingSince = $null
    while ($true) {
        $state = Get-BtState

        if ($state.Healthy) {
            $missingSince = $null
            if (-not $lastOk) { Write-Log "Bluetooth OK: $($state.Text)" }
            $lastOk = $true
        } else {
            # Adaptador ausente sin "dispositivo desconocido": puede estar
            # re-enumerandose; darle un margen antes de actuar.
            $act = $true
            if (-not $state.Device -and -not $state.Unknown.Count) {
                if (-not $missingSince) {
                    $missingSince = Get-Date
                    Write-Log "Adaptador no presente. Esperando hasta $MissingGraceSeconds s por si reaparece..."
                }
                $act = ((Get-Date) - $missingSince).TotalSeconds -ge $MissingGraceSeconds
            }

            if ($act) {
                if ($repairs -ge $MaxRepairs) {
                    Write-Log "AVISO: el Bluetooth sigue con error tras $repairs reparaciones. Me rindo."
                    Write-Log '=== Script finalizado ==='
                    exit 2
                }
                $repairs++
                Write-Log "FALLO detectado ($($state.Text)). Reparacion $repairs de $MaxRepairs..."
                $lastOk = Repair-Bluetooth -State $state
                $missingSince = $null
                if ($lastOk) {
                    Write-Log 'Bluetooth restaurado correctamente.'
                    # Tras reparar se vigila un rato mas por si recae
                    $minEnd = (Get-Date).AddSeconds(30)
                    if ($deadline -lt $minEnd) { $deadline = $minEnd }
                }
                continue
            }
        }

        # Solo se termina con el Bluetooth bien (si falla, el limite de
        # reparaciones de arriba es lo que acaba saliendo del bucle)
        if ($state.Healthy -and (Get-Date) -ge $deadline) { break }
        Start-Sleep -Seconds $CheckIntervalSeconds
    }

    if ($repairs -eq 0) { Write-Log "Bluetooth OK durante $MonitorSeconds s de vigilancia. No se requiere accion." }
    Write-Log '=== Script finalizado ==='
    exit 0
}
catch {
    Write-Log "ERROR inesperado: $($_.Exception.Message)"
    exit 1
}
