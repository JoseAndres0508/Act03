# Actividad 03 – Carga ETL con arquitectura Medallion y SCD

Flujo ETL en **SQL Server (T-SQL)** que carga clientes desde CSV, los limpia y publica dimensiones con **SCD0, SCD1, SCD2, SCD3, SCD4 y SCD6**.

## Integrantes

| Carné | Nombre | Responsabilidad |
|---|---|---|
| 207420728 | José Andrés Ortiz Marín | Base, esquemas, tablas Bronze/Stage, README, conteos |
| 208740690 | Sebastián Rojas Hernández | Ingesta a Bronze, control de lotes, logs, evidencias |
| 208850932 | Fabián Zamora Araya | Limpieza y validación en Silver, arquitectura, diagrama |
| 208810804 | Sebastián Salazar Díaz | Gold: SCD0, SCD1, SCD2 |
| 208790086 | Kendall Rodríguez Saenz | Gold: SCD3, SCD4, SCD6, consultas de historial |

## Arquitectura

```
CSV (data/source) → bronze.ClienteRaw → stage.Cliente / stage.ClienteRechazado → gold.* → consultas de verificación
```

| Capa | Esquema | Contenido |
|---|---|---|
| Control | `etl` | `LoteCarga`: archivo, fechas, estado y conteos por lote |
| Bronze | `bronze` | `ClienteRaw`: copia cruda del CSV (todo texto) + lote, archivo y fecha de ingesta |
| Silver | `stage` | `Cliente` (datos limpios y tipados) y `ClienteRechazado` (con motivo) |
| Gold | `gold` | `DimCliente`, `DimClienteSCD2`, `HistClienteSCD4`, `DimClienteSCD6` |

Detalle en `docs/arquitectura-medallion.md` y `docs/reglas-scd.md`.

## Reglas SCD aplicadas

| Atributo | Método |
|---|---|
| `fecha_registro` | SCD0 – no cambia; si llega distinto se reporta |
| `correo`, `nombre` | SCD1 – se sobrescribe |
| `segmento` | SCD2 – nueva versión con vigencia |
| `ciudad` | SCD3 – ciudad actual y anterior |
| cambios de atributos | SCD4 – historial en tabla separada |
| `segmento` + `ciudad` | SCD6 – híbrido 1 + 2 + 3 |

## Requisitos

- Microsoft SQL Server y SQL Server Management Studio (SSMS).
- Permisos para crear bases de datos y ejecutar `BULK INSERT`.

## Cómo ejecutar

### 1. Colocar los CSV
Copiar a `data/source/`:
- `clientes_lote_inicial.csv`
- `clientes_lote_posterior.csv`

Formato: separador coma, con encabezado, fechas `YYYY-MM-DD`, columnas en este orden:
`id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion`

> **Importante:** `BULK INSERT` lee la ruta desde el **servidor** SQL Server. La ruta del CSV en `sql/02_cargar_archivos_a_bronze.sql` debe ser accesible para el servicio de SQL Server (ajustar la ruta a la máquina local).

### 2. Crear la base (una sola vez)
1. `sql/00_crear_base_datos_y_esquemas.sql` → crea la base `Act03_Medallion` y los esquemas `etl`, `bronze`, `stage`, `gold`.
2. `sql/01_crear_tablas_y_bronze_stage.sql` → crea las tablas de control, Bronze y Stage.

### 3. Carga inicial
3. `sql/02_cargar_archivos_a_bronze.sql` (con `clientes_lote_inicial.csv`)
4. `sql/03_transformar_y_validar_stage.sql`
5. `sql/04_crear_dimensiones_gold.sql` (solo la primera vez)
6. `sql/05_aplicar_scd0_scd1_scd2.sql`
7. `sql/06_aplicar_scd3_scd4_scd6.sql`
8. `sql/07_consultas_verificacion.sql`

### 4. Carga posterior
Repetir los pasos **3, 4, 6, 7 y 8** con `clientes_lote_posterior.csv`.

### 5. Prueba de reproceso
Volver a ejecutar la carga posterior: el control de `etl.LoteCarga` evita cargar dos veces el mismo archivo y Gold no debe generar registros duplicados.

## Estructura del proyecto

```
├── README.md
├── docs/            arquitectura y reglas SCD
├── data/source/     CSV de entrada
├── sql/             scripts 00 a 07 (ejecutar en orden)
├── logs/            ejecuciones.md: lotes, conteos y errores
└── entregables/     resultados de cada carga y evidencias (capturas)
```