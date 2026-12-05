# Registro de ejecuciones

Responsable: Sebastián Rojas Hernández

Una fila por cada ejecución de `sql/02_cargar_archivos_a_bronze.sql`, con los conteos que quedan en `etl.LoteCarga` después de correr `03`. Los reprocesos también se anotan, aunque no creen lote.

Consulta para llenar la tabla:

```sql
SELECT LoteCargaId, NombreArchivo, FechaInicio, FechaFin, Estado,
       FilasBronze, FilasStage, FilasRechazadas
FROM Act03_Medallion.etl.LoteCarga
ORDER BY LoteCargaId;
```

| # | Fecha y hora | Archivo | LoteCargaId | Estado | Filas Bronze | Filas Stage | Filas rechazadas | Errores u observaciones |
|---|---|---|---|---|---|---|---|---|
| 1 | 2026-12-04 20:58:42 | `clientes_lote_inicial.csv` | 1 | OK | 15 | 15 | 0 | Cuadre OK (15 = 15 + 0) |
| 2 | 2026-12-04 21:03:40 | `clientes_lote_posterior.csv` | 2 | OK | 19 | 13 | 6 | Cuadre OK (19 = 13 + 6). El primer intento de `03` falló (ver errores) y dejó el lote en ERROR; al re-ejecutar `03` corregido volvió a OK |
| 3 | 2026-12-04 21:10 | `clientes_lote_posterior.csv` (reproceso) | — | — | — | — | — | Mensaje "ya fue cargado (lote OK)". No se creó lote nuevo: `etl.LoteCarga` sigue con 2 lotes |

Evidencias: `entregables/evidencias/02_bronze_lote_inicial.png`, `02_bronze_lote_posterior.png`, `02_reproceso_lote_posterior.png`.

## Control de calidad entre capas

En cada lote debe cumplirse: **Filas Bronze = Filas Stage + Filas rechazadas**.

| Lote | Bronze | Stage | Rechazadas | Cuadre |
|---|---|---|---|---|
| 1 | 15 | 15 | 0 | SI |
| 2 | 19 | 13 | 6 | SI |

## Errores encontrados

| Fecha y hora | Script | Mensaje | Solución |
|---|---|---|---|
| 2026-12-04 20:45–20:47 | `02` | `Msg 4860: Cannot bulk load. The file "...\data\sourceclientes_lote_inicial.csv" does not exist` (3 intentos, lotes en ERROR) | Faltaba el `\` al final de `@RutaCarpeta`. Se corrigió la ruta. Los lotes quedaron en ERROR y el control permitió reintentar |
| 2026-12-04 20:57 | `02` | `Msg 208: Invalid object name 'etl.LoteCarga'` | La base se había recreado sin correr `01`. Se ejecutaron `00` y `01` y se repitió la carga desde cero |
| 2026-12-04 21:04 | `03` | `Msg 2714: There is already an object named '#Limpio' in the database` | Las tablas temporales quedaban vivas en la misma ventana de SSMS. Se agregó `DROP TABLE IF EXISTS` al inicio de `03`, `05` y `06`, y `03` ahora deja el lote en OK al terminar bien |
| 2026-12-04 21:06 | `06` | (sin error) Se ejecutó dos veces sobre el lote 2 | La segunda ejecución devolvió todos los contadores en 0 y no duplicó historial ni versiones: demuestra el reproceso seguro |
