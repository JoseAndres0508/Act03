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
| 1 | | `clientes_lote_inicial.csv` | | | | | | |
| 2 | | `clientes_lote_posterior.csv` | | | | | | |
| 3 | | `clientes_lote_posterior.csv` (reproceso) | — | — | — | — | — | Debe mostrar el mensaje "ya fue cargado (lote OK)" y no crear lote |

## Control de calidad entre capas

En cada lote debe cumplirse: **Filas Bronze = Filas Stage + Filas rechazadas**.

## Errores encontrados

| Fecha y hora | Script | Mensaje | Solución |
|---|---|---|---|
| | | | |
