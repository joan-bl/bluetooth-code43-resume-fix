# Bluetooth Intel AX210 falla (Código 43) al salir de suspensión/hibernación – Informe técnico completo

> Placa Gigabyte Z390 AORUS ELITE · i9-9900K · Windows LTSC · BIOS F12c
>
> **Resumen en una línea:** el adaptador Bluetooth (USB interno) deja de funcionar tras reanudar desde suspensión (S3) o hibernación; hay que deshabilitar y habilitar el controlador en el Administrador de dispositivos para recuperarlo. Se ha probado cambio de tarjeta, drivers, ajustes de energía, header USB y actualización de BIOS, sin una solución definitiva.

Este documento unifica cuatro informes escritos en distintos momentos del proceso de diagnóstico. Se mantiene el orden cronológico para que se vea qué se probó, qué parecía funcionar y por qué se descartó cada hipótesis.

---

## 1. Resumen ejecutivo

- **Síntoma:** tras salir de suspensión (S3) o de hibernación, el Bluetooth deja de estar disponible. En el Administrador de dispositivos aparece con triángulo amarillo y **Código 43**.
- **Recuperación manual:** Administrador de dispositivos → Bluetooth → deshabilitar controlador → habilitar controlador. (Antes, con la tarjeta Realtek, reinstalar el driver también lo recuperaba temporalmente.)
- **Reproducibilidad:** el fallo era 100 % reproducible tras S3. En arranque en frío, reinicio y uso prolongado sin suspender, funciona bien.
- **Se ha probado:** dos tarjetas distintas (Realtek y Intel AX210), drivers limpios, ajustes de energía de Windows, cambio de header USB interno, desactivar VBS, y actualización de BIOS de F10 a F12c.
- **Estado actual:** tras la BIOS F12c el problema desapareció durante un tiempo y se dio por solucionado, pero **volvieron los errores poco después**. Lo último que se probó (valores de registro para desactivar la gestión de energía USB del dispositivo) **no funcionó**.
- **Lo que se busca:** ayuda de la comunidad para encontrar una causa raíz o una solución duradera.

---

## 2. Sistema

| Componente | Detalle |
|---|---|
| CPU | Intel i9-9900K |
| Placa base | Gigabyte Z390 AORUS ELITE-CF, Rev 1.0 (sin Bluetooth ni WiFi integrados) |
| GPU | RTX 3080 |
| RAM | 32 GB DDR4 3200 MHz (XMP activo) |
| PSU | NZXT C850 |
| BIOS inicial | F10 (05/11/2021) |
| BIOS actual | F12c (2025) |
| Tarjeta WiFi/Bluetooth original | TP-Link Archer TX20E (WiFi por PCIe, Bluetooth Realtek por cable USB 2.0 interno al header F_USB) |
| Tarjeta WiFi/Bluetooth actual | Intel AX210 PCIe (Wi-Fi 6E, Bluetooth 5.2/5.3), Bluetooth por cable USB interno |
| Chipset USB | Controlador xHCI Intel (serie 300) |
| Identificador USB del Bluetooth AX210 | VID_8087 / PID_0032 (confirmar en Detalles → Id. de hardware) |
| Sistema operativo | Windows 11 Enterprise LTSC (24H2 / LTSC 2024), sin bloatware adicional. El primer informe lo llamaba por error "Windows 10 IoT Enterprise LTSC, build 10.0.26100.784"; el build 26100 corresponde a Windows 11 24H2. |
| Versiones de driver | Intel WiFi: 23.150.0.4 · Intel Bluetooth: 23.90.0.8 · Controlador USB xHCI Intel: 10.0.26100.9711 |

**Particularidad importante:** la placa no tiene Bluetooth integrado. Todo el Bluetooth depende del cable USB interno de la tarjeta WiFi, conectado a un header F_USB.

### Estados de energía disponibles (`powercfg /a`)

- S3 clásico (suspensión a RAM)
- Hibernar
- Inicio rápido
- **No** usa Modern Standby.

### Configuración de BIOS revisada (con BIOS F10)

- ErP → Disabled
- Platform Power Management → Disabled
- CEC → Disabled
- Configuración USB normal
- Sin configuración agresiva de energía activada.

---

## 3. Comportamiento observado

Datos de la fase con la tarjeta Realtek:

| Estado | Resultado |
|---|---|
| Arranque en frío | Funciona |
| Reinicio | Funciona |
| Uso prolongado sin suspender | Funciona |
| Salida de suspensión | Código 43 |
| Reinstalación del driver | Vuelve a funcionar |
| Nueva suspensión | Vuelve a fallar |

Patrón: **el fallo se da exclusivamente en la transición de energía (resume).** No hay síntomas de desconexión aleatoria durante el uso normal.

---

## 4. Cronología completa

### Fase 1 – Tarjeta TP-Link TX20E (Bluetooth Realtek) y ajustes de Windows

**Problema:** tras reanudar de S3 aparece Código 43 en "Realtek Bluetooth Adapter" y el dispositivo deja de estar disponible.

Acciones:

- Desactivado el ahorro de energía en concentradores USB.
- Desactivada la suspensión selectiva USB global.
- Desactivado Fast Startup (`powercfg -h off`).
- Desactivado el ahorro de energía en Realtek Bluetooth Adapter.
- Probado desactivar el ahorro de energía en el controlador USB eXtensible Intel.
- Desinstalación completa del driver (con eliminación de software) y reinstalación limpia con la herramienta oficial de TP-Link. Comprobado que Windows no mete un driver genérico distinto.
- Abierta la caja, desconectado y reconectado el cable USB interno.

**Resultado:** el fallo persiste tras S3.

**Descartado en esta fase:** emparejamientos corruptos, caché Bluetooth, servicio `bthserv`, suspensión selectiva USB, Fast Startup, driver incorrecto, error de instalación, inestabilidad general USB, fallo en frío, fuente insuficiente.

**Hipótesis de entonces:** el módulo Bluetooth Realtek entra en estado de bajo consumo (D3) al suspender y no responde al volver a D0, por lo que Windows lo marca como "device failed" (Código 43). Fallo de reanudación del firmware/controlador del radio USB, específico de la transición S3 → S0. El informe original añadía que la combinación Realtek USB Bluetooth + suspensión S3 en placas de esa generación es conocida por comportamientos de este tipo (hipótesis luego descartada, ver fase 3).

### Fase 1b – Workaround: usar solo hibernación (S4)

Como solución provisional se evitó S3:

- `powercfg -h on` (activa hibernación, S4).
- Opciones de energía: Suspender tras → **Nunca**; Hibernar tras → X minutos.
- Suspensión selectiva USB → Deshabilitado (Opciones avanzadas → USB).
- Ahorro de energía desactivado en el Bluetooth y en concentradores raíz/genéricos USB.

**Resultado:** Bluetooth correcto en arranque en frío y tras hibernar, sin Código 43. Se consideró una solución "estructural y limpia", con la conclusión de que la única forma de recuperar S3 estable sería cambiar el módulo Bluetooth por uno Intel (AX200/AX210) u otro chipset.

Para volver al estado de fábrica desde este workaround: Suspender tras → 10 min, Hibernar tras → Nunca; reactivar suspensión selectiva USB; reactivar el ahorro en Bluetooth; opcionalmente `powercfg -h off`.

### Fase 2 – Volver a estado de fábrica para reproducir el fallo

1. Restaurados los valores predeterminados en todos los planes de energía.
2. Reactivada la suspensión selectiva USB.
3. Reactivado el ahorro en concentradores USB.
4. Reactivado el ahorro en dispositivos Bluetooth.
5. `powercfg -h on` (restaura hibernación e inicio rápido).

**Resultado:** fallo reproducido; el Código 43 vuelve tras salir de S3.

### Fase 3 – Cambio de hardware: Realtek → Intel AX210

Procedimiento:

1. Desinstalación completa de Realtek Bluetooth y Realtek WiFi (eliminando el software del controlador).
2. Eliminación de "Generic Bluetooth Adapter".
3. Apagado completo.
4. Desconexión física de la corriente.
5. Sustitución de la tarjeta.
6. Conexión del cable USB interno.
7. Arranque limpio.

Instalación: Windows detecta Intel AX210. Instalación manual de los drivers oficiales Intel WiFi y Bluetooth. Confirmado en el Administrador de dispositivos: Intel Wi-Fi 6E AX210 e Intel Wireless Bluetooth. Estable en arranque en frío.

**Resultado de la prueba de suspensión:** tras salir de S3, **Código 43** en Intel Wireless Bluetooth (triángulo amarillo).

**Conclusión:** el problema no era Realtek, ni la tarjeta, ni el driver.

### Fase 4 – Pruebas adicionales con la AX210

- **Cambio de header USB interno (F_USB):** intercambio entre el header de la refrigeración líquida y el del Bluetooth. El fallo persiste. Descartados: header defectuoso, regulación de 5 V local, puerto USB físico.
- **Desactivación de Integridad de memoria (VBS / Core Isolation):** el fallo persiste.
- Restauración de planes de energía, desactivación de suspensión selectiva USB, pruebas con hibernación y verificación del cableado: sin cambios en S3.

**Diagnóstico de entonces:** con dos chipsets distintos fallando igual, dos headers USB probados, drivers limpios, energía de Windows restaurada y virtualización descartada, la variable restante era el firmware: gestión de S3 defectuosa en BIOS F10 (posible bug ACPI / reanudación USB).

### Fase 5 – Actualización de BIOS (F10 → F12c)

Versiones disponibles para Rev 1.0: F11 (estable) y F12c (la más reciente, con parches SMM, correcciones CVE de firmware y cambios internos más profundos). Se eligió F12c.

Procedimiento:

1. USB formateado en FAT32.
2. Q-Flash.
3. Instalación de BIOS F12c.
4. Load Optimized Defaults.
5. Reactivación de XMP (DDR4 3200).

**Resultado inmediato:** sistema estable. Múltiples ciclos de suspensión con reanudación correcta, Bluetooth funcional y conexión real con auriculares verificada. El Código 43 ya no se reproducía.

**Diagnóstico entonces:** bug en el firmware F10 (gestión ACPI S3, controlador xHCI, reenumeración USB interno en wake). Solución: actualizar a F12c. Se dio por solucionado con estas recomendaciones: no tocar más la BIOS, no reinstalar drivers innecesariamente, mantener la configuración de energía por defecto, guardar el USB de BIOS, crear un punto de restauración de Windows.

### Fase 6 – El problema vuelve tras la BIOS F12c

Tras un tiempo funcionando, **los errores volvieron a aparecer**. Esto contradice el diagnóstico de la fase 5: la BIOS F12c pudo haber mitigado el problema, pero no era la causa raíz (o al menos no la única).

Lo observado actualmente:

- Al despertar de suspensión o hibernación, el Bluetooth se apaga.
- Se recupera deshabilitando y habilitando el controlador en el Administrador de dispositivos.
- Esto ocurre cada vez que se reanuda desde suspensión o hibernación.

### Fase 7 – Ajuste de registro (sin éxito)

Se probó crear en el registro, bajo la ruta del dispositivo Bluetooth, dos valores DWORD a 0:

`HKLM\SYSTEM\CurrentControlSet\Enum\USB\VID_8087&PID_0032\<instancia>\Device Parameters`

- `EnhancedPowerManagementEnabled` = 0 (no existía; se creó)
- `SelectiveSuspendEnabled` = 0 (no existía; se creó)

En esa misma clave ya existía `DeviceSelectiveSuspended` (valor 1). Es un indicador de estado que escribe el propio controlador USB, no un ajuste, por lo que no se modificó.

Tras reiniciar y probar una suspensión, **el problema siguió igual** y los cambios se revirtieron (eliminados ambos valores creados, con reinicio posterior).

---

## 5. Resumen de todo lo probado

| Prueba | Resultado |
|---|---|
| Desactivar ahorro de energía en concentradores USB | Sin efecto sobre el Código 43 en S3 |
| Desactivar suspensión selectiva USB (global) | Sin efecto |
| Desactivar ahorro de energía en el dispositivo Bluetooth | Sin efecto |
| Desactivar ahorro de energía en el controlador USB xHCI Intel | Sin efecto |
| Desactivar Fast Startup (`powercfg -h off`) | Sin efecto |
| Reinstalación limpia del driver (Realtek, con herramienta oficial) | Recupera temporalmente, falla otra vez en la siguiente suspensión |
| Reconectar cable USB interno | Sin efecto |
| Cambio de tarjeta Realtek → Intel AX210 | El mismo fallo |
| Instalación limpia de drivers Intel WiFi y Bluetooth oficiales | El mismo fallo |
| Cambio de header F_USB | El mismo fallo |
| Desactivar Integridad de memoria (VBS) | El mismo fallo |
| Restaurar planes de energía a valores predeterminados | El mismo fallo |
| Usar solo hibernación (S4, sin S3) con la tarjeta Realtek | Funcionaba (workaround) |
| Actualizar BIOS F10 → F12c | Mejoró un tiempo; el fallo volvió |
| Valores de registro `EnhancedPowerManagementEnabled` y `SelectiveSuspendEnabled` a 0 | Sin efecto; revertido |

---

## 6. Hipótesis y estado del diagnóstico

Hipótesis que se fueron descartando:

1. Bug de reanudación del módulo Bluetooth Realtek → descartado (la AX210 falla igual).
2. Tarjeta defectuosa → descartado (dos tarjetas distintas).
3. Header USB o cable → descartado (dos headers probados).
4. Configuración de energía de Windows → descartado (restaurada y modificada de varias formas).
5. Virtualización (VBS) → descartado.
6. Firmware BIOS F10 → mejoró con F12c, pero el fallo volvió, por lo que no parece la causa raíz completa.

Hipótesis que siguen abiertas (sin verificar):

- Reenumeración del controlador xHCI Intel de la serie 300 al reanudar desde S3/S4, o interacción entre el firmware y el controlador xHCI.
- Problema de reanudación del puerto USB interno al que se conecta el Bluetooth, independiente del dispositivo conectado.
- Versión concreta del driver Bluetooth o del controlador xHCI de Intel con un bug de resume.
- Interacción con otro dispositivo o software (por ejemplo, refrigeración líquida en el otro header, DAC/auriculares, utilidades de la placa).

---

## 7. Preguntas abiertas para la comunidad

1. ¿Alguien ha visto este patrón (Código 43 tras S3/S4) en placas Z390 con adaptadores Bluetooth internos por header F_USB, y con qué se resolvió?
2. ¿Hay combinaciones conocidas de versión de BIOS (F11, F12c u otras) y driver xHCI/Bluetooth Intel que corrijan la reanudación USB?
3. ¿Qué diagnóstico recomendáis para ver exactamente qué falla en la reanudación (logs de eventos, `powercfg /energy`, trazas ETW, `setupapi.dev.log`)?
4. ¿Merece la pena probar un dongle Bluetooth USB externo o conectar el Bluetooth a un puerto distinto (por ejemplo, un puerto trasero del chipset en vez del header interno)?
5. ¿Se puede automatizar el reinicio del dispositivo al reanudar (tarea programada con `pnputil /restart-device`) como solución práctica?

---

## 8. Solución de parche (implementada 2026-11-16)

> **Implementado** en `Fix-BluetoothOnResume.ps1` + `Install-BluetoothResumeTask.ps1` (en la carpeta raíz del proyecto). El instalador copia el script a `C:\Scripts\` y registra la tarea `\Bluetooth\Fix Bluetooth On Resume` (SYSTEM, disparada por Power-Troubleshooter ID 1). Log en `C:\Scripts\Logs\BluetoothResumeFix.log`.
>
> Nota: existe una instancia fantasma del adaptador (`USB\VID_8087&PID_0032\6&2AF6C4ED&0&1`, del header USB anterior) además de la real (`...&0&2`). El script identifica el adaptador por Id. de hardware y solo entre dispositivos presentes, para no confundirlas.

Planteamiento original:

Automatizar lo que se hace a mano: reiniciar el dispositivo Bluetooth cada vez que el sistema reanuda.

1. Obtener el InstanceId del Bluetooth:

   ```powershell
   Get-PnpDevice -Class Bluetooth | Where-Object FriendlyName -like "*Intel*" | Select FriendlyName, InstanceId
   ```

2. Crear `C:\Scripts\bt-reset.ps1`:

   ```powershell
   Start-Sleep -Seconds 5
   $id = "USB\VID_8087&PID_0032\XXXXXXXX"   # InstanceId real
   pnputil /restart-device "$id"
   ```

3. Crear una tarea programada:
   - Desencadenador: al producirse un evento → Registro: System, Origen: Power-Troubleshooter, Id. de evento: 1.
   - Acción: `powershell.exe -ExecutionPolicy Bypass -File C:\Scripts\bt-reset.ps1`.
   - Ejecutar como SYSTEM, con los privilegios más altos.

Es un parche, no una causa raíz, pero evitaría el paso manual.

---

## 9. Datos nuevos: cuándo falla exactamente (31/12/2026)

Se cruzó cada reanudación (Power-Troubleshooter, evento 1) con los fallos del adaptador (BTHUSB, evento 17), del 16/11 al 31/12/2026:

| Cómo vuelve el PC | `TargetState` | Veces | Con fallo del Bluetooth |
|---|---|---|---|
| De **suspensión (S3)** | 4 | 17 | **17** |
| De **apagado con Inicio rápido** | 6 | 24 | **0** |

- **El fallo no es aleatorio:** en este periodo ha ocurrido en todas las salidas de S3 y en ninguna salida de apagado con Inicio rápido. Parecía intermitente porque se mezclaban los dos casos.
- En hibernación (`TargetState` 5) el registro histórico muestra reanudaciones con fallo y sin él; no se ha analizado a fondo.
- **Resultado del parche** desde la versión del 01/12/2026: 7 salidas de S3, 7 fallos y 7 reparaciones automáticas al primer intento. En 5 bastó con reiniciar el adaptador (Código 43) y en 2 hubo que reiniciar el concentrador USB (adaptador desaparecido, 04/12 y 15/12).
- **Origen del despertar poco fiable:** Windows atribuye casi todas las salidas de S3 a la tarjeta de red por cable (I219-V), aunque no tiene cable. En la última, `powercfg /lastwake` señala también un receptor USB de teclado y ratón, y Windows registra actividad de teclado o ratón en el mismo segundo. No se ha comprobado si esa tarjeta tiene relación con el fallo.

---

## 10. Información pendiente de añadir antes de publicar

Estos datos ayudarían mucho a quien intente ayudar y no constan en los informes originales. Las versiones de driver ya están en la tabla de la sección 2. Pendiente de rellenar (opcional):

- [ ] Si el fallo vuelve también en **hibernación (S4)** desde la BIOS F12c (en S3 sí, ver apartado 9), y cuánto tiempo pasó entre la actualización de BIOS y la reaparición del problema.
- [ ] Si algo cambió en el sistema entre la actualización de BIOS y la reaparición del fallo (actualizaciones de Windows, drivers, software nuevo).
- [ ] Eventos del Visor de eventos justo en la reanudación (System, Kernel-PnP, USB, Power-Troubleshooter).
- [ ] Salida de `powercfg /a` y `powercfg /requests` actuales.
- [ ] Captura de las Propiedades del dispositivo Bluetooth con el código de error completo.
- [ ] Qué hay conectado en el otro header F_USB (refrigeración líquida) y si hay otros dispositivos USB internos.
