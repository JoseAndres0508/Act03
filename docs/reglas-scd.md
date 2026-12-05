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

<!-- ===== Parte SCD3 / SCD4 / SCD6 y diferencia SCD2 vs SCD4: Kendall ===== -->
