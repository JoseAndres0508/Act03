# Resultados de la carga inicial

Responsable: Sebastián Rojas Hernández · Archivo: `data/source/clientes_lote_inicial.csv`

Orden ejecutado: `02` → `03` → `04` → `05` → `06` → `07`. Capturas en `entregables/evidencias/` con el prefijo `inicial_`.

## 1. Lote registrado

| LoteCargaId | Estado | Filas Bronze | Filas Stage | Filas rechazadas |
|---|---|---|---|---|
| 1 | OK | 15 | 15 | 0 |

Esperado: 15 filas en Bronze, 15 en Stage y 0 rechazadas (el lote inicial solo trae registros válidos).

Capturas: `evidencias/02_bronze_lote_inicial.png`, `evidencias/03_stage_lote_inicial.png` (CuadreOK = SI)

## 2. Conteos entre capas

| Capa | Tabla | Filas esperadas | Filas obtenidas |
|---|---|---|---|
| Bronze | `bronze.ClienteRaw` | 15 | 15 ✔ |
| Silver | `stage.Cliente` | 15 | 15 ✔ |
| Silver | `stage.ClienteRechazado` | 0 | 0 ✔ |
| Gold | `gold.DimCliente` | 15 | 15 ✔ |
| Gold | `gold.DimClienteSCD2` | 15 (una versión actual por cliente) | 15 (15 vigentes) ✔ |
| Gold | `gold.DimClienteSCD6` | 15 (una versión actual por cliente) | 15 (15 vigentes) ✔ |
| Gold | `gold.HistClienteSCD4` | 0 (todavía no hay cambios) | 0 ✔ |

Captura: `evidencias/07a_conteos_lote_inicial.png`

## 3. Estado de Gold después de la carga

Todos los clientes quedan con una sola versión vigente (`EsActual = 1`) en SCD2 y SCD6, y `ciudad_anterior` en NULL.

Capturas: `evidencias/04_tablas_gold.png`, `evidencias/05_scd012_lote_inicial.png` (15 clientes nuevos), `evidencias/06_scd346_lote_inicial.png` (15 nuevos en SCD6), `evidencias/07b_estado_gold_lote_inicial.png`

## 4. Observaciones

- Resultado igual al esperado en todas las capas.
- Las 4 consultas de integridad (1.5 de `07`) no devolvieron filas.
- Preparación de la base: `evidencias/00_esquemas.png` y `evidencias/01_tablas.png`.
- Se respetaron las tildes (UTF-8) en Bronze y Stage.
