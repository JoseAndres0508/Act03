# Resultados de la carga posterior

Responsable: Sebastián Rojas Hernández · Archivo: `data/source/clientes_lote_posterior.csv`

Orden ejecutado: `02` → `03` → `05` → `06` → `07`, y después un reproceso del mismo archivo. Capturas en `entregables/evidencias/` con el prefijo `posterior_`.

## 1. Lote registrado

| LoteCargaId | Estado | Filas Bronze | Filas Stage | Filas rechazadas |
|---|---|---|---|---|
| 2 | OK | 19 | 13 | 6 |

Esperado: 19 filas en Bronze, 13 en Stage y 6 rechazadas (Bronze = Stage + rechazadas).

Capturas: `evidencias/02_bronze_lote_posterior.png`, `evidencias/03_stage_lote_posterior.png` (CuadreOK = SI)

## 2. Registros rechazados en Silver

| id_cliente | Caso en el CSV | Motivo esperado (texto de `03`) | Motivo obtenido |
|---|---|---|---|
| (vacío) | Mario Pérez sin id | `id_cliente vacio` | `id_cliente vacio` ✔ |
| 18 | `lucia.navarro-correo.test` | `correo invalido (formato)` | `correo invalido (formato)` ✔ |
| 19 | segmento vacío | `segmento vacio` | `segmento vacio` ✔ |
| 20 | `fecha_registro = 2026-13-40` | `fecha_registro invalida (esperado YYYY-MM-DD)` | `fecha_registro invalida (esperado YYYY-MM-DD)` ✔ |
| A21 | id no numérico | `id_cliente no numerico` | `id_cliente no numerico` ✔ |
| 17 | primera fila del id (`esteban.rojas@correo.test`) | `DUPLICADO: …` (empatan en `fecha_actualizacion` y `03` conserva la fila más tardía del archivo, `esteban.rojas2@correo.test`) | `DUPLICADO: id_cliente repetido en el lote...` ✔ (se conservó `esteban.rojas2@correo.test`) |

Capturas: `evidencias/03_stage_lote_posterior.png`, `evidencias/07a_conteos_lote_posterior.png` (consulta 1.4)

## 3. Qué pasó con cada caso en Gold

| id_cliente | Cambio en el archivo | Método | Resultado esperado | Obtenido |
|---|---|---|---|---|
| 16, 17 | Clientes nuevos | Inserción | Fila nueva en `DimCliente`, `DimClienteSCD2` y `DimClienteSCD6` (el 17 con correo `esteban.rojas2@correo.test`) | ClientesNuevos = 2; 16 y 17 en las tres tablas ✔ |
| 3 | Correo nuevo | SCD1 + SCD4 | Correo sobrescrito en `DimCliente`; una fila en `HistClienteSCD4` | `maria.solis@correo.test` → `maria.solis@nuevo.test`; HistId 1 ✔ |
| 5 | Segmento Plata → Oro | SCD2 + SCD6 + SCD4 | Versión anterior cerrada (`EsActual = 0`) y una nueva vigente | Plata cerrada el 2026-12-03; Oro vigente hasta 9999-12-31 (SCD2 y SCD6); HistId 4 ✔ |
| 7 | Ciudad Puntarenas → San Carlos | SCD3 + SCD6 + SCD4 | `ciudad_actual = San Carlos`, `ciudad_anterior = Puntarenas` | San Carlos / Puntarenas en DimCliente y SCD6; HistId 2 ✔ |
| 9 | Segmento Básico → Plata y ciudad San Carlos → Alajuela | SCD2 + SCD3 + SCD6 + SCD4 | Nueva versión por segmento y ciudad actual/anterior en todas sus filas de SCD6 | Básico cerrada y Plata vigente; ambas filas SCD6 con Alajuela / San Carlos; HistId 3 y 5 ✔ |
| 2 | `fecha_registro` 2024-02-03 → 2025-06-01 | SCD0 | No cambia en Gold; queda reportado como alerta | Gold conserva 2024-02-03; alerta en `gold.AlertaSCD0` (recibido 2025-06-01) ✔ |
| 4 | Mismos datos con espacios y mayúsculas | Limpieza en Silver | Sin cambio en Gold | Sin cambio: correo y ciudad quedaron limpios en Silver ✔ |
| 1, 6, 8, 10, 12 | Sin cambios | — | Sin cambio en Gold | Sin cambio ✔ |

Capturas: `evidencias/05_scd012_lote_posterior.png`, `evidencias/06_scd346_lote_posterior.png`, `evidencias/07b_estado_gold_lote_posterior.png`, `evidencias/07c_scd6_fechas_lote_posterior.png`

## 4. Conteos entre capas

| Tabla | Filas esperadas | Filas obtenidas |
|---|---|---|
| `gold.DimCliente` | 17 | 17 ✔ |
| `gold.DimClienteSCD2` | 19 (17 vigentes + 2 cerradas: clientes 5 y 9) | 19 (17 vigentes) ✔ |
| `gold.DimClienteSCD6` | 19 (17 vigentes + 2 cerradas) | 19 (17 vigentes) ✔ |
| `gold.HistClienteSCD4` | 5 (correo de 3, segmento de 5, ciudad de 7, segmento y ciudad de 9) | 5 ✔ |

Captura: `evidencias/07a_conteos_lote_posterior.png` (consultas 1.2 y 1.3)

## 5. Reproceso del mismo archivo

Al ejecutar otra vez `02` con `clientes_lote_posterior.csv`:

- Mensaje esperado: "El archivo clientes_lote_posterior.csv ya fue cargado (lote OK). No se vuelve a cargar."
- `etl.LoteCarga` no tiene lotes nuevos y los conteos de Gold no cambian.

| Comprobación | Resultado |
|---|---|
| Lotes en `etl.LoteCarga` antes / después | 2 / 2 ✔ (no se creó lote 3) |
| Filas en `gold.DimClienteSCD2` antes / después | 19 / 19 ✔ |

Captura: `evidencias/02_reproceso_lote_posterior.png`

## 6. Observaciones

- Todos los resultados coinciden con lo esperado.
- Las 4 consultas de integridad (1.5 de `07`) no devolvieron filas: sin duplicados, una sola versión vigente por cliente y ningún archivo cargado dos veces.
- `06` se ejecutó dos veces sobre el lote 2: la segunda vez todos los contadores salieron en 0 y el historial siguió con 5 filas (reproceso seguro, ver `06_scd346_lote_posterior.png`).
- Segmento en fecha pasada: el cliente 5 hoy es Oro, pero al 2026-12-01 era Plata (consultas 2.6 y 2.7, `07c_scd6_fechas_lote_posterior.png`).
- Un primer intento de `03` falló por tablas temporales (ver `logs/ejecuciones.md`); se corrigió y se re-ejecutó sin perder datos.
