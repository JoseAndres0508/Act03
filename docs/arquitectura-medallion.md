# Arquitectura Medallion – Actividad 03

La carga de clientes sigue la arquitectura Medallion dentro de una sola base de datos SQL Server (`Act03_Medallion`). Cada capa vive en su propio esquema y cada una tiene una responsabilidad distinta.

**Recorrido:** archivos CSV → `bronze.ClienteRaw` → `stage.Cliente` / `stage.ClienteRechazado` → tablas `gold.*` → consultas de verificación.

Diagrama: [`diagrama-flujo.png`](diagrama-flujo.png)

## 1. Resumen por capa

| Capa Medallion | Esquema SQL Server | Tablas | Responsabilidad |
|---|---|---|---|
| Fuente | (archivos) `data/source/` | `clientes_lote_inicial.csv`, `clientes_lote_posterior.csv` | Entrada. No es una capa; son los archivos que envía el sistema transaccional. |
| Control | `etl` | `LoteCarga` | Registrar cada ejecución: archivo, fechas, estado y conteos por capa. |
| Bronze | `bronze` | `ClienteRaw` | Copia cruda del CSV, todo como texto, sin reglas de negocio. |
| Silver | `stage` | `Cliente`, `ClienteRechazado` | Limpieza, tipado, validación y separación de rechazados. |
| Gold | `gold` | `DimCliente`, `DimClienteSCD2`, `HistClienteSCD4`, `DimClienteSCD6` (y opcional `AlertaSCD0`) | Modelo analítico con las reglas SCD aplicadas. |

## 2. Detalle de cada capa

### Control (`etl`)
- **`etl.LoteCarga`**: una fila por archivo cargado. Guarda `NombreArchivo`, `FechaInicio`/`FechaFin`, `Estado` (`EN PROCESO`, `OK`, `ERROR`) y los conteos `FilasBronze`, `FilasStage` y `FilasRechazadas`.
- Permite la **trazabilidad** (saber de qué archivo y cuándo vino cada fila) y evitar el reproceso del mismo archivo.
- Todas las demás tablas de datos llevan `LoteCargaId` para enlazarse con esta tabla.

### Bronze (`bronze`)
- **`bronze.ClienteRaw`**: las 7 columnas del CSV como `NVARCHAR`, más `LoteCargaId`, `ArchivoOrigen` y `FechaIngesta`.
- Todo se guarda como texto para **no perder ni rechazar nada** al cargar, aunque el dato venga sucio (fechas mal escritas, ids vacíos, etc.).
- Solo se **agregan** lotes; nunca se actualiza ni se borra un lote anterior.
- No se aplica ninguna regla SCD ni de calidad en esta capa.

### Silver (`stage`)
Script: `sql/03_transformar_y_validar_stage.sql`. Trabaja sobre el último lote de Bronze.

- **`stage.Cliente`**: datos limpios y con tipos correctos (`id_cliente` INT, fechas DATE). Una fila válida por `id_cliente` por lote.
- **`stage.ClienteRechazado`**: las filas que no pasaron, con sus valores originales en texto, el `LoteCargaId` y el `MotivoRechazo`.

**Limpieza aplicada**
- Se recortan espacios (`LTRIM`/`RTRIM`) y se eliminan saltos de línea, tabulaciones y BOM que dejan los archivos CSV.
- Los valores vacíos pasan a `NULL`.
- El correo se pasa a minúscula.

**Reglas de validación**

| # | Campo | Regla | Motivo de rechazo |
|---|---|---|---|
| 1 | `id_cliente` | No vacío | `id_cliente vacio` |
| 2 | `id_cliente` | Solo dígitos, entero mayor que 0 | `id_cliente no numerico` |
| 3 | `nombre` | No vacío | `nombre vacio` |
| 4 | `correo` | No vacío | `correo vacio` |
| 5 | `correo` | Formato `algo@dominio.ext`, un solo `@`, sin espacios | `correo invalido (formato)` |
| 6 | `ciudad` | No vacía | `ciudad vacia` |
| 7 | `segmento` | No vacío | `segmento vacio` |
| 8 | `fecha_registro` | No vacía y convertible a DATE (`YYYY-MM-DD`) | `fecha_registro vacia` / `invalida` |
| 9 | `fecha_actualizacion` | No vacía y convertible a DATE (`YYYY-MM-DD`) | `fecha_actualizacion vacia` / `invalida` |
| 10 | `id_cliente` | Único dentro del lote | `DUPLICADO: ...` |

- Si una fila incumple varias reglas, el motivo lista todas, separadas por `; `.
- **Duplicados:** entre las filas válidas con el mismo `id_cliente` se conserva la de `fecha_actualizacion` más reciente (si empatan, la última del archivo). Las demás van a rechazados con motivo `DUPLICADO`.
- **Cuadre:** `FilasBronze = FilasStage + FilasRechazadas`. El script verifica esta igualdad y falla si no se cumple.
- **Re-ejecución:** si el lote ya tenía filas en Silver, se borran y se recalculan; Bronze no se toca.

**¿Por qué se guardan los rechazados en vez de borrarlos?**
- Permiten auditar qué se rechazó y por qué.
- El área dueña del dato puede corregirlo en el origen.
- Se puede demostrar que ningún registro se perdió (Bronze = Stage + Rechazados).

### Gold (`gold`)
Aquí se aplican las reglas SCD, leyendo solo de `stage.Cliente`.

| Tabla | Contenido | Métodos SCD |
|---|---|---|
| `gold.DimCliente` | Estado actual del cliente: `nombre`, `correo`, `fecha_registro`, `ciudad_actual`, `ciudad_anterior` | SCD0, SCD1, SCD3 |
| `gold.DimClienteSCD2` | Versiones de `segmento` con clave sustituta, `FechaInicio`, `FechaFin` y `EsActual` | SCD2 |
| `gold.HistClienteSCD4` | Historial separado de cambios (`Atributo`, `ValorAnterior`, `ValorNuevo`, `FechaCambio`) | SCD4 |
| `gold.DimClienteSCD6` | Dimensión híbrida: versión por `segmento` (2), `ciudad_actual` sobrescrita (1) y `ciudad_anterior` (3) | SCD6 |
| `gold.AlertaSCD0` *(opcional)* | Cambios de `fecha_registro` detectados y no aplicados | SCD0 |

El detalle de cada método está en [`reglas-scd.md`](reglas-scd.md).

## 3. Movimiento entre capas

| Paso | Script | Origen → Destino | Qué ocurre |
|---|---|---|---|
| 1 | `02_cargar_archivos_a_bronze.sql` | CSV → `bronze.ClienteRaw` | Se registra el lote y se carga el archivo con `BULK INSERT`; se evita cargar dos veces el mismo archivo. |
| 2 | `03_transformar_y_validar_stage.sql` | `bronze.ClienteRaw` → `stage.Cliente` / `stage.ClienteRechazado` | Limpieza, validación, duplicados y conteos en `etl.LoteCarga`. |
| 3 | `05` y `06` | `stage.Cliente` → `gold.*` | Se aplican SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6. |
| 4 | `07_consultas_verificacion.sql` | `etl`, `bronze`, `stage`, `gold` | Conteos entre capas, estado actual, historial y rechazados. |

## 4. Principios de diseño

- **Una capa, una responsabilidad:** Bronze conserva, Silver depura, Gold modela.
- **Separación por esquema:** cada capa está aislada en un esquema, lo que facilita permisos y mantenimiento.
- **Trazabilidad por lote:** toda fila lleva `LoteCargaId`, así se puede rastrear hasta el archivo original.
- **Datos crudos inmutables:** Bronze nunca se sobrescribe, por lo que siempre se puede reconstruir Silver y Gold.
- **Gold solo lee datos validados:** ningún registro inválido llega al modelo analítico.
