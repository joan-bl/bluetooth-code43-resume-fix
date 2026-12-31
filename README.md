# Arreglo automático del Bluetooth al salir de suspensión

Tarea programada de Windows que **repara automáticamente el adaptador Bluetooth al salir de suspensión o hibernación** si aparece con el **Código 43** o si desaparece y se convierte en un "Dispositivo USB desconocido". Probado con una Intel AX210 en una placa Gigabyte Z390, con Windows 11 LTSC 24H2.

> **¿Usas otro adaptador?** Mira el apartado [Usarlo con otro adaptador](#usarlo-con-otro-adaptador) antes de instalar.

## Qué problema resuelve

Al salir de suspensión o hibernación, el Bluetooth (tarjeta Intel AX210) a veces deja de funcionar. Pasa de dos formas:

- **Código 43:** en el Administrador de dispositivos aparece con un triángulo amarillo. Se arreglaba a mano deshabilitando y volviendo a habilitar el dispositivo.
- **Desaparece:** unos segundos después de despertar, el adaptador se cae y en *Controladoras de bus serie universal* aparece **"Dispositivo USB desconocido (Error de solicitud de descriptor de dispositivo)"**. A veces aparecen dos: el otro es un aparato que va conectado al mismo concentrador USB (en este PC, uno de NZXT). Es el caso menos frecuente de los dos.

En este PC falla al volver de **Suspender**, pero no al encenderlo después de **Apagar** (datos en el apartado 9 de `docs/informe-tecnico.md`).

Este script lo hace solo.

## Usarlo con otro adaptador

El script identifica el adaptador por su Id. de hardware. Por defecto es `USB\VID_8087&PID_0032\` (Intel AX210). Para averiguar el tuyo, abre PowerShell y ejecuta:

```powershell
Get-PnpDevice -Class Bluetooth -PresentOnly | Select-Object FriendlyName, InstanceId
```

Copia el principio del `InstanceId` de tu adaptador (hasta la última `\` incluida) y ponlo en el valor por defecto de `$InstanceIdPrefix`, al principio de `Fix-BluetoothOnResume.ps1`. Después ejecuta el instalador.

## Cómo funciona (en sencillo)

1. El PC sale de suspensión o hibernación.
2. Windows anota en su registro de eventos que "se ha reanudado".
3. Una **tarea programada** está pendiente de ese aviso y lanza el script automáticamente, en segundo plano. No ves ninguna ventana.
4. El script espera 10 segundos a que Windows termine de despertar y **vigila el Bluetooth durante 2 minutos** (el fallo a veces llega 20 o 30 segundos después de despertar):
   - **Si está bien todo el rato:** no hace nada.
   - **Si tiene error (Código 43):** lo deshabilita y lo vuelve a habilitar (lo mismo que se hace a mano). Si no se arregla, lo intenta una segunda vez y prueba otro método (`pnputil`).
   - **Si ha desaparecido (Dispositivo USB desconocido):** reinicia el concentrador USB al que va conectado. Eso hace que el adaptador vuelva a conectarse desde cero.
5. Además, si el Bluetooth se cae en cualquier otro momento, Windows lo anota (evento *BTHUSB 17*) y eso también lanza el script.
6. Apunta todo lo que ha hecho en un archivo de texto (el "log").

Tú no tienes que hacer nada.

## Dónde está cada cosa

| Qué | Dónde |
|---|---|
| Script que se ejecuta de verdad | `C:\Scripts\Fix-BluetoothOnResume.ps1` |
| Log (lo que ha ido haciendo) | `C:\Scripts\Logs\BluetoothResumeFix.log` |
| Tarea programada | Programador de tareas → carpeta **Bluetooth** → **Fix Bluetooth On Resume** |
| Originales e instalador | Esta carpeta |

> El script que se ejecuta es la **copia de `C:\Scripts`**. Si algún día se cambia el de esta carpeta, hay que volver a ejecutar el instalador para que se copie.

### Contenido de esta carpeta

```
Fix-BluetoothOnResume.ps1          ← el script (el instalador lo copia a C:\Scripts)
Install-BluetoothResumeTask.ps1    ← instala / desinstala la tarea programada
docs/
  informe-tecnico.md               ← diagnóstico completo: todo lo probado y las hipótesis abiertas
  investigacion-externa-codigo43.pdf
```

No cambies el nombre de los dos `.ps1`: la tarea instalada y el instalador los buscan por ese nombre.

## Cómo comprobar que funciona

Después de salir de suspensión, abre el log: pega `C:\Scripts\Logs\BluetoothResumeFix.log` en el Explorador de archivos y ábrelo con el Bloc de notas. Las últimas líneas te dicen qué pasó:

- `Bluetooth OK durante 120 s de vigilancia. No se requiere accion.` → estaba bien, no hizo falta tocar nada.
- `Bluetooth restaurado correctamente.` → **tenía el error y lo ha arreglado solo.**
- `Tras reiniciar el concentrador: ...` → el adaptador había desaparecido y lo ha recuperado reiniciando el concentrador USB.
- `AVISO: el Bluetooth sigue con error tras 3 reparaciones.` → no lo ha conseguido; reinicia el PC y revisa el log.

## Cosas que se pueden hacer con el instalador

Todo se hace con el archivo **`Install-BluetoothResumeTask.ps1`** de esta carpeta. Pide permisos de administrador: di que **Sí**.

### Reinstalar (por ejemplo, si se cambia el script)
Clic derecho sobre `Install-BluetoothResumeTask.ps1` → **Ejecutar con PowerShell** → aceptar el aviso.

### Quitarlo del todo
1. Abre esta carpeta en el Explorador de archivos.
2. Escribe `powershell` en la barra de direcciones (donde sale la ruta) y pulsa Enter. Se abre una ventana azul o negra ya situada en esta carpeta.
3. Escribe esto y pulsa Enter:
   ```
   powershell -ExecutionPolicy Bypass -File .\Install-BluetoothResumeTask.ps1 -Uninstall
   ```

### Si el Bluetooth falla pero el script dice "OK"
Puede pasar que el Bluetooth no funcione pero Windows no marque el error. En ese caso se puede instalar una variante que **reinicia el Bluetooth siempre** al despertar, esté bien o mal. Inconveniente: los auriculares se desconectan y reconectan unos segundos cada vez. Se hace igual que "Quitarlo del todo", pero con este comando:
```
powershell -ExecutionPolicy Bypass -File .\Install-BluetoothResumeTask.ps1 -AlwaysRestart
```
Para volver al modo normal, reinstala sin `-AlwaysRestart` (clic derecho → Ejecutar con PowerShell).

### Ejecutarlo a mano sin esperar a una suspensión
Programador de tareas → carpeta **Bluetooth** → clic derecho en **Fix Bluetooth On Resume** → **Ejecutar**. Luego mira el log.

## Detalles técnicos (por si alguien más tiene que mirarlo)

- **Disparadores:** registro *System*, origen *Microsoft-Windows-Power-Troubleshooter*, ID de evento **1** (cada reanudación de suspensión S3 o hibernación S4); y origen *BTHUSB*, ID **17** ("el adaptador no se usará, se descargó el controlador"), que Windows registra cuando el adaptador se cae.
- **Cuenta:** SYSTEM, con los privilegios más altos. Si ya se está ejecutando, no se lanza una segunda copia. Se corta a los 10 minutos como máximo.
- **Cómo identifica el adaptador:** por su Id. de hardware, `USB\VID_8087&PID_0032\`, y solo entre los dispositivos conectados. Hay una entrada "fantasma" con el mismo nombre (`...\6&2AF6C4ED&0&1`) que dejó el header USB anterior; el script la ignora. La buena es la que acaba en `...&0&2`.
- **Cuándo da error por bueno:** el estado tiene que ser `OK` y el código de problema `0`. Cualquier otro valor se trata como fallo.
- **Fallo tardío:** se han visto casos en que el adaptador está bien a los 10 s y se cae a los 20-30 s (evento BTHUSB 3, *timeout* de un comando, seguido de BTHUSB 17). Al caerse se re-enumera mal y queda como `USB\VID_0000&PID_0002\6&2AF6C4ED&0&2` (error de descriptor). Deshabilitar/habilitar no sirve porque el adaptador ya no existe; lo que lo recupera es reiniciar su concentrador padre, `USB\VID_05E3&PID_0608\5&356B5377&0&11` (Genesys, el que da servicio a los headers USB internos). El script lo encuentra solo: Windows guarda el "padre" del adaptador aunque ya no esté presente. Primero prueba `pnputil /restart-device` sobre el concentrador; si no basta, lo deshabilita y lo habilita.
- **Esperas:** 10 s al principio; después vigila 120 s comprobando cada 3 s. Si el adaptador falta sin que haya "dispositivo desconocido", espera 20 s por si se está re-enumerando antes de actuar. Tras cada reparación comprueba durante 15-20 s y sigue vigilando al menos 30 s más. Como máximo hace 3 reparaciones.
- **Tamaño del log:** cuando pasa de 1 MB, el log se renombra a `.log.old` y se empieza uno nuevo.
- **Permisos:** en `C:\Scripts` solo los administradores y SYSTEM pueden escribir; los usuarios normales solo pueden leer. Es así porque ese script se ejecuta con permisos máximos.
- Esto es un **parche**: no arregla la causa del fallo (ver `docs/informe-tecnico.md`), solo evita tener que arreglarlo a mano.
