# Resultados de la carga posterior

Responsable: Sebastián Rojas Hernández · Archivo: `data/source/clientes_lote_posterior.csv`

Orden ejecutado: `02` → `03` → `05` → `06` → `07`, y después un reproceso del mismo archivo. Capturas en `entregables/evidencias/` con el prefijo `posterior_`.

## 1. Lote registrado

| LoteCargaId | Estado | Filas Bronze | Filas Stage | Filas rechazadas |
|---|---|---|---|---|
| | | | | |

Esperado: 19 filas en Bronze, 13 en Stage y 6 rechazadas (Bronze = Stage + rechazadas).

Captura: `evidencias/posterior_01_lote.png`

## 2. Registros rechazados en Silver

| id_cliente | Caso en el CSV | Motivo esperado (texto de `03`) | Motivo obtenido |
|---|---|---|---|
| (vacío) | Mario Pérez sin id | `id_cliente vacio` | |
| 18 | `lucia.navarro-correo.test` | `correo invalido (formato)` | |
| 19 | segmento vacío | `segmento vacio` | |
| 20 | `fecha_registro = 2026-13-40` | `fecha_registro invalida (esperado YYYY-MM-DD)` | |
| A21 | id no numérico | `id_cliente no numerico` | |
| 17 | primera fila del id (`esteban.rojas@correo.test`) | `DUPLICADO: …` (empatan en `fecha_actualizacion` y `03` conserva la fila más tardía del archivo, `esteban.rojas2@correo.test`) | |

Captura: `evidencias/posterior_02_rechazados.png`

## 3. Qué pasó con cada caso en Gold

| id_cliente | Cambio en el archivo | Método | Resultado esperado | Obtenido |
|---|---|---|---|---|
| 16, 17 | Clientes nuevos | Inserción | Fila nueva en `DimCliente`, `DimClienteSCD2` y `DimClienteSCD6` (el 17 con correo `esteban.rojas2@correo.test`) | |
| 3 | Correo nuevo | SCD1 + SCD4 | Correo sobrescrito en `DimCliente`; una fila en `HistClienteSCD4` | |
| 5 | Segmento Plata → Oro | SCD2 + SCD6 + SCD4 | Versión anterior cerrada (`EsActual = 0`) y una nueva vigente | |
| 7 | Ciudad Puntarenas → San Carlos | SCD3 + SCD6 + SCD4 | `ciudad_actual = San Carlos`, `ciudad_anterior = Puntarenas` | |
| 9 | Segmento Básico → Plata y ciudad San Carlos → Alajuela | SCD2 + SCD3 + SCD6 + SCD4 | Nueva versión por segmento y ciudad actual/anterior en todas sus filas de SCD6 | |
| 2 | `fecha_registro` 2024-02-03 → 2025-06-01 | SCD0 | No cambia en Gold; queda reportado como alerta | |
| 4 | Mismos datos con espacios y mayúsculas | Limpieza en Silver | Sin cambio en Gold | |
| 1, 6, 8, 10, 12 | Sin cambios | — | Sin cambio en Gold | |

Captura: `evidencias/posterior_03_casos.png`

## 4. Conteos entre capas

| Tabla | Filas esperadas | Filas obtenidas |
|---|---|---|
| `gold.DimCliente` | 17 | |
| `gold.DimClienteSCD2` | 19 (17 vigentes + 2 cerradas: clientes 5 y 9) | |
| `gold.DimClienteSCD6` | 19 (17 vigentes + 2 cerradas) | |
| `gold.HistClienteSCD4` | 5 (correo de 3, segmento de 5, ciudad de 7, segmento y ciudad de 9) | |

Captura: `evidencias/posterior_04_conteos.png`

## 5. Reproceso del mismo archivo

Al ejecutar otra vez `02` con `clientes_lote_posterior.csv`:

- Mensaje esperado: "El archivo clientes_lote_posterior.csv ya fue cargado (lote OK). No se vuelve a cargar."
- `etl.LoteCarga` no tiene lotes nuevos y los conteos de Gold no cambian.

| Comprobación | Resultado |
|---|---|
| Lotes en `etl.LoteCarga` antes / después | |
| Filas en `gold.DimClienteSCD2` antes / después | |

Captura: `evidencias/posterior_05_reproceso.png`

## 6. Observaciones

-
