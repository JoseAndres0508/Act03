# Resultados de la carga inicial

Responsable: Sebastián Rojas Hernández · Archivo: `data/source/clientes_lote_inicial.csv`

Orden ejecutado: `02` → `03` → `04` → `05` → `06` → `07`. Capturas en `entregables/evidencias/` con el prefijo `inicial_`.

## 1. Lote registrado

| LoteCargaId | Estado | Filas Bronze | Filas Stage | Filas rechazadas |
|---|---|---|---|---|
| | | | | |

Esperado: 15 filas en Bronze, 15 en Stage y 0 rechazadas (el lote inicial solo trae registros válidos).

Captura: `evidencias/inicial_01_lote.png`

## 2. Conteos entre capas

| Capa | Tabla | Filas esperadas | Filas obtenidas |
|---|---|---|---|
| Bronze | `bronze.ClienteRaw` | 15 | |
| Silver | `stage.Cliente` | 15 | |
| Silver | `stage.ClienteRechazado` | 0 | |
| Gold | `gold.DimCliente` | 15 | |
| Gold | `gold.DimClienteSCD2` | 15 (una versión actual por cliente) | |
| Gold | `gold.DimClienteSCD6` | 15 (una versión actual por cliente) | |
| Gold | `gold.HistClienteSCD4` | 0 (todavía no hay cambios) | |

Captura: `evidencias/inicial_02_conteos.png`

## 3. Estado de Gold después de la carga

Todos los clientes quedan con una sola versión vigente (`EsActual = 1`) en SCD2 y SCD6, y `ciudad_anterior` en NULL.

Captura: `evidencias/inicial_03_gold.png`

## 4. Observaciones

-
