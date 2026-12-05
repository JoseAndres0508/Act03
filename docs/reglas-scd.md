# Reglas SCD

Cada atributo de cliente recibe **un** tratamiento, según cuánto valor tiene su historial para el negocio.

## Resumen por atributo

| Atributo | SCD | Tabla Gold | Qué pasa cuando cambia |
|---|---|---|---|
| `fecha_registro` | SCD0 | `gold.DimCliente` | No se modifica. Se registra una alerta en `gold.AlertaSCD0`. |
| `nombre`, `correo` | SCD1 | `gold.DimCliente` | Se sobrescribe. Sin historial en la dimensión. |
| `segmento` | SCD2 | `gold.DimClienteSCD2` | Se cierra la versión vigente y se inserta una nueva. |
| `ciudad` | SCD3 | `gold.DimCliente` | *(ver parte SCD3/4/6)* |
| correo, ciudad, segmento | SCD4 | `gold.HistClienteSCD4` | *(ver parte SCD3/4/6)* |
| segmento + ciudad | SCD6 | `gold.DimClienteSCD6` | *(ver parte SCD3/4/6)* |

## SCD0, SCD1 y SCD2 (script `05_aplicar_scd0_scd1_scd2.sql`)

### SCD0: `fecha_registro`
- **Justificación:** la fecha en que el cliente se registró es un hecho histórico. Si llega distinta, lo más probable es un error en el origen, no un cambio real.
- **Regla:** el valor guardado nunca se actualiza. La diferencia queda en `gold.AlertaSCD0` (`ValorGuardado`, `ValorRecibido`, lote), una sola vez por lote y valor.
- **Caso de demo:** cliente 2. Llega `2025-06-01` y Gold conserva `2024-02-03`.

### SCD1: `nombre` y `correo`
- **Justificación:** solo importa el dato vigente. Un correo corregido no necesita historial en la dimensión.
- **Regla:** `UPDATE` directo en `gold.DimCliente`, solo si el valor realmente cambió. No se tocan clientes sin cambios.
- **Efecto adicional:** el cambio de correo se registra en `gold.HistClienteSCD4` (SCD4), leyendo el valor anterior en la misma sentencia del `UPDATE` (`OUTPUT deleted/inserted`). Es necesario porque el correo solo existe en `DimCliente` y, una vez sobrescrito, ya no se puede recuperar.
- **Caso de demo:** cliente 3. `maria.solis@correo.test` pasa a `maria.solis@nuevo.test`.

### SCD2: `segmento`
- **Justificación:** el segmento define condiciones comerciales y se analiza a lo largo del tiempo. Un reporte de hace un año debe mostrar el segmento que el cliente tenía entonces.
- **Regla:**
  1. Se cierra la versión vigente: `FechaFin = fecha_actualizacion`, `EsActual = 0`.
  2. Se inserta una versión nueva: `FechaInicio = fecha_actualizacion`, `FechaFin = 9999-12-31`, `EsActual = 1`.
- **Vigencia:** `FechaFin = 9999-12-31` marca la versión abierta. La consulta puntual es `FechaInicio <= fecha AND fecha < FechaFin`, sin tratar `NULL`.
- **Integridad:** un índice único filtrado garantiza una sola versión vigente por cliente.
- **Caso de demo:** clientes 5 (Plata → Oro) y 9 (Básico → Plata), cada uno con dos versiones.

### Clientes nuevos
Se insertan en `gold.DimCliente` (`ciudad_anterior = NULL`) y en `gold.DimClienteSCD2` como versión vigente, con `FechaInicio = fecha_actualizacion`.

### Reproceso seguro
Todos los cambios se condicionan a "valor realmente distinto". Ejecutar `05` dos veces sobre el mismo lote no crea versiones, alertas ni historial duplicado. Un lote anterior al ya aplicado se rechaza (error 50006) para no revertir datos más nuevos.

### Respuestas de cierre
1. **¿Qué se pierde si todo fuera SCD1?** Todo el historial. No se sabría qué segmento tenía un cliente antes, y los reportes pasados cambiarían retroactivamente.
2. **¿Segmento de un cliente en una fecha pasada?** Se busca en `gold.DimClienteSCD2` la fila del cliente con `FechaInicio <= fecha AND fecha < FechaFin`.

```sql
SELECT segmento
FROM gold.DimClienteSCD2
WHERE id_cliente = 5
  AND FechaInicio <= '2026-12-01' AND '2026-12-01' < FechaFin;   -- Plata
```

## SCD3, SCD4 y SCD6 (script `06_aplicar_scd3_scd4_scd6.sql`)

`06` se ejecuta justo después de `05`, sobre el mismo lote.

### SCD3: `ciudad`
- **Justificación:** interesa la ciudad actual y la inmediata anterior (por ejemplo, para medir mudanzas recientes), no toda la secuencia.
- **Regla:** en `gold.DimCliente`, si la ciudad cambió: `ciudad_anterior = ciudad_actual` y `ciudad_actual = ciudad nueva`. Solo se guarda **un** valor anterior; un segundo cambio pisa al primero.
- **Detección:** se compara `stage.Cliente.ciudad` contra `DimCliente.ciudad_actual`. El script `05` nunca toca esa columna.
- **Caso de demo:** cliente 7. `Puntarenas` pasa a `San Carlos`; queda `ciudad_actual = San Carlos` y `ciudad_anterior = Puntarenas`.

### SCD4: historial separado
- **Justificación:** la dimensión se mantiene liviana, con una fila actual por cliente, y la auditoría de cambios vive en otra tabla.
- **Regla:** cada cambio de `correo`, `ciudad` o `segmento` inserta una fila en `gold.HistClienteSCD4` con `Atributo`, `ValorAnterior`, `ValorNuevo`, `FechaCambio` y `LoteCargaId`.
- **Quién escribe qué:**
  - `05` registra el **correo**. Solo existe en `DimCliente` y, una vez sobrescrito, el valor anterior se pierde. Por eso se lee en el mismo `UPDATE` (`OUTPUT deleted/inserted`).
  - `06` registra **ciudad** (contra `DimCliente`) y **segmento** (contra la versión vigente de `DimClienteSCD6`). `05` ya cerró la versión en `DimClienteSCD2`, así que esa tabla no sirve para detectarlo.
- **Caso de demo:** tras el lote posterior, `HistClienteSCD4` tiene 5 filas: 1 correo (cliente 3), 2 ciudades (7 y 9) y 2 segmentos (5 y 9).

### SCD6: segmento (2) + ciudad actual (1) + ciudad anterior (3)
- **Justificación:** permite analizar por el segmento que el cliente tenía entonces y, a la vez, filtrar por su ciudad de hoy sin recorrer versiones.
- **Regla:**
  - **Cambia el segmento (SCD2):** se cierra la versión vigente (`FechaFin = fecha_actualizacion`, `EsActual = 0`) y se inserta una nueva con `FechaFin = 9999-12-31`.
  - **Cambia la ciudad (SCD1 + SCD3):** `ciudad_actual` = ciudad nueva y `ciudad_anterior` = la que había, en **todas** las versiones del cliente.
  - **Cambian ambos:** primero se actualiza la ciudad en todas las filas y después se inserta la versión nueva copiando esa ciudad. Así ninguna versión queda con una ciudad desactualizada.
- **Caso de demo (SCD6 completo):** cliente 9. Dos versiones (`Básico` y `Plata`), y las dos muestran `ciudad_actual = Alajuela` y `ciudad_anterior = San Carlos`.

### Reproceso seguro
Igual que en `05`: todo se condiciona a "valor realmente distinto", así que ejecutar `06` dos veces sobre el mismo lote no duplica versiones ni historial. Un lote anterior al ya aplicado se rechaza (error 50010). Si faltan clientes del lote en `DimCliente`, avisa que se debe ejecutar `05` primero (error 50009).

### SCD2 vs SCD4 (pregunta de cierre #3)

| | SCD2 | SCD4 |
|---|---|---|
| Dónde vive el historial | En la misma dimensión | En una tabla aparte (`HistClienteSCD4`) |
| Filas por cliente en la dimensión | Varias, una por versión | Una sola, la actual |
| Clave | Sustituta (`ClienteSK`) + vigencia (`FechaInicio`/`FechaFin`/`EsActual`) | Clave de negocio; el historial guarda qué cambió y cuándo |
| Ventaja | Consultar "cómo era" con un solo `JOIN` por fecha | Dimensión liviana; historial de varios atributos juntos |
| Costo | La dimensión crece con cada cambio | Reconstruir el estado en una fecha exige trabajar sobre el historial |

### Consultas de demostración
Están en la parte 2 de `sql/07_consultas_verificacion.sql`: estado actual, alertas SCD0, historial SCD2 de un cliente, historial SCD4, vista SCD6 y segmento de un cliente en una fecha pasada (`FechaInicio <= fecha AND fecha < FechaFin`).
