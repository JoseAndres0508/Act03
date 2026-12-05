# Distribución de tareas – Actividad 03 (Medallion + SCD)

> Objetivo: que cada quien avance **en paralelo** sin esperar al otro.
> La clave es el **CONTRATO** (sección 1): todos usan los mismos nombres de tablas y columnas desde el minuto 0. Si cada uno respeta el contrato, los scripts encajan solos al final.

---

## 0. Resumen rápido (quién hace qué)

| # | Integrante | Carné | Scripts SQL | Documentos / entregables |
|---|---|---|---|---|
| 1 | **José Andrés Ortiz Marín** | 207420728 | `00`, `01`, parte "conteos/rechazados" de `07` | `README.md` |
| 2 | **Sebastián Rojas Hernández** | 208740690 | `02` | `logs/ejecuciones.md`, `entregables/resultados_carga_inicial.md`, `entregables/resultados_carga_posterior.md`, revisar CSV |
| 3 | **Fabián Zamora Araya** | 208850932 | `03` | `docs/arquitectura-medallion.md`, `docs/diagrama-flujo.png` |
| 4 | **Sebastián Salazar Díaz** | 208810804 | `04` (parte A), `05` | `docs/reglas-scd.md` (SCD0, SCD1, SCD2) |
| 5 | **Kendall Rodríguez Saenz** | 208790086 | `04` (parte B), `06`, parte "historial SCD" de `07` | `docs/reglas-scd.md` (SCD3, SCD4, SCD6) |

**Presentación (50 pts de defensa):** cada uno explica SU parte. Orden de exposición = orden del flujo: José → Rojas → Fabián → Salazar → Kendall.

---

## 1. CONTRATO (todos lo respetan, nadie lo cambia sin avisar al grupo)

### Base y esquemas
- Base de datos: `Act03_Medallion`
- Esquemas: `etl`, `bronze`, `stage`, `gold`

### Columnas del CSV (en este orden, con encabezado)
`id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion`
- Separador: coma. Fechas en formato `YYYY-MM-DD`.
- Archivos: `data/source/clientes_lote_inicial.csv` y `data/source/clientes_lote_posterior.csv`

### Tablas (nombre → columnas importantes)

| Tabla | Columnas | Dueño |
|---|---|---|
| `etl.LoteCarga` | `LoteCargaId` (identity), `NombreArchivo`, `FechaInicio`, `FechaFin`, `Estado` ('EN PROCESO' / 'OK' / 'ERROR'), `FilasBronze`, `FilasStage`, `FilasRechazadas` | José |
| `bronze.ClienteRaw` | las 7 columnas del CSV **todas como texto (NVARCHAR)** + `LoteCargaId`, `ArchivoOrigen`, `FechaIngesta` | José |
| `stage.Cliente` | `id_cliente` INT, `nombre`, `correo`, `ciudad`, `segmento` (texto), `fecha_registro` DATE, `fecha_actualizacion` DATE, `LoteCargaId` | José |
| `stage.ClienteRechazado` | las 7 columnas como texto + `LoteCargaId`, `MotivoRechazo` | José |
| `gold.DimCliente` | `id_cliente`, `nombre`, `correo`, `fecha_registro`, `ciudad_actual`, `ciudad_anterior`, `FechaUltimaActualizacion`, `LoteCargaId` | Salazar |
| `gold.DimClienteSCD2` | `ClienteSK` (identity), `id_cliente`, `segmento`, `FechaInicio`, `FechaFin` (NULL o 9999-12-31), `EsActual` (BIT), `LoteCargaId` | Salazar |
| `gold.HistClienteSCD4` | `HistId` (identity), `id_cliente`, `Atributo`, `ValorAnterior`, `ValorNuevo`, `FechaCambio`, `LoteCargaId` | Kendall |
| `gold.DimClienteSCD6` | `ClienteSK` (identity), `id_cliente`, `segmento` (SCD2), `ciudad_actual` (SCD1, se sobrescribe en TODAS las versiones), `ciudad_anterior` (SCD3), `FechaInicio`, `FechaFin`, `EsActual`, `LoteCargaId` | Kendall |
| `gold.AlertaSCD0` *(opcional)* | `id_cliente`, `ValorGuardado`, `ValorRecibido`, `LoteCargaId`, `Fecha` | Salazar |

### Qué atributo usa qué SCD (decisión del grupo)

| Atributo | SCD | Qué pasa cuando cambia |
|---|---|---|
| `fecha_registro` | **SCD0** | NO se toca. Se detecta y se reporta (alerta). |
| `correo`, `nombre` | **SCD1** | Se sobrescribe en `gold.DimCliente`. Sin historial. |
| `segmento` | **SCD2** | Se cierra la fila vieja (`FechaFin`, `EsActual=0`) y se inserta una nueva. |
| `ciudad` | **SCD3** | `ciudad_anterior = ciudad_actual`, `ciudad_actual = nueva`. |
| todos (correo, ciudad, segmento) | **SCD4** | `DimCliente` queda con lo actual; cada cambio se escribe en `HistClienteSCD4`. |
| segmento + ciudad | **SCD6** | Nueva versión por segmento (2), ciudad actual sobrescrita en todas las filas del cliente (1), ciudad anterior guardada (3). |

### Orden de ejecución (para el README y la demo)
1. `00` → `01` (una sola vez)
2. Lote inicial: `02` → `03` → `04` (una vez) → `05` → `06` → `07`
3. Lote posterior: `02` → `03` → `05` → `06` → `07`
4. Re-ejecutar el lote posterior: **no debe duplicar nada** (control de Rojas en `02`).

---

## 2. Detalle por persona

### 1) José Andrés Ortiz Marín – Infraestructura y README
**Archivos:** `sql/00_crear_base_datos_y_esquemas.sql`, `sql/01_crear_tablas_y_bronze_stage.sql`, `README.md`, consultas de conteo en `sql/07_consultas_verificacion.sql`.

Tareas:
- `00`: crear la base `Act03_Medallion` y los 4 esquemas.
- `01`: crear `etl.LoteCarga`, `bronze.ClienteRaw`, `stage.Cliente`, `stage.ClienteRechazado` **exactamente** como dice el contrato.
- `README.md`: cómo crear la base, dónde poner los CSV (y que la ruta debe ser accesible para SQL Server), orden de ejecución (sección 1).
- En `07`: consultas de **conteo entre capas por lote** (filas Bronze = filas Stage + filas Rechazadas) y listado de rechazados con su motivo.

Depende de: nadie. **Es el primero que debe terminar** (idealmente en 15–20 min) y hacer push, porque los demás lo prueban sobre sus tablas. Mientras tanto los demás escriben usando el contrato.

Para la defensa debe explicar: por qué Bronze guarda todo como texto (para no perder nada aunque venga sucio), y para qué sirve `etl.LoteCarga` (trazabilidad: saber de qué archivo y cuándo vino cada fila).

---

### 2) Sebastián Rojas Hernández – Ingesta a Bronze, logs y evidencias de carga
**Archivos:** `sql/02_cargar_archivos_a_bronze.sql`, `logs/ejecuciones.md`, `entregables/resultados_carga_inicial.md`, `entregables/resultados_carga_posterior.md`.

Tareas:
- `02`: registrar el lote en `etl.LoteCarga` (estado 'EN PROCESO'), cargar el CSV con `BULK INSERT` a `bronze.ClienteRaw` llenando `LoteCargaId`, `ArchivoOrigen`, `FechaIngesta`; actualizar conteo `FilasBronze`.
- **Control anti-reproceso:** si ese `NombreArchivo` ya tiene un lote con estado 'OK', no se vuelve a cargar (responde la pregunta de cierre #4).
- Revisar que los CSV que están creando cumplan con la sección 3 de este documento.
- `logs/ejecuciones.md`: tabla con lote, archivo, fecha, filas por capa, rechazos, errores.
- `entregables/*.md`: pegar resultados/capturas de las consultas de `07` después de cada carga (capturas en `entregables/evidencias/`).

Depende de: **José** (tabla `etl.LoteCarga` y `bronze.ClienteRaw`). Puede escribir el script ya con el contrato.

Para la defensa: cómo se evita cargar dos veces el mismo archivo; que Bronze nunca se actualiza, solo se agregan lotes.

---

### 3) Fabián Zamora Araya – Silver (limpieza y validación) + arquitectura
**Archivos:** `sql/03_transformar_y_validar_stage.sql`, `docs/arquitectura-medallion.md`, `docs/diagrama-flujo.png`.

Tareas:
- `03`: tomar las filas del **último lote** de `bronze.ClienteRaw` y:
  - recortar espacios (TRIM), poner correo en minúscula;
  - validar: `id_cliente` numérico y no vacío, `nombre` no vacío, `correo` con `@`, fechas convertibles (TRY_CONVERT), `segmento` y `ciudad` no vacíos;
  - duplicados por `id_cliente` dentro del lote: se queda el de `fecha_actualizacion` más reciente, el otro va a rechazados con motivo 'DUPLICADO';
  - válidos → `stage.Cliente`; inválidos → `stage.ClienteRechazado` con `MotivoRechazo` claro;
  - actualizar `FilasStage` y `FilasRechazadas` en `etl.LoteCarga`.
- `docs/arquitectura-medallion.md`: qué hace cada capa (Bronze/Silver/Gold/Control) y qué tabla corresponde a cada una (copiar la tabla del enunciado y ampliarla).
- `docs/diagrama-flujo.png`: CSV → bronze.ClienteRaw → stage.Cliente / stage.ClienteRechazado → gold.* → consultas. (draw.io, PowerPoint o a mano y foto, lo más rápido.)

Depende de: **José** (tablas stage). Puede probar insertando a mano 3–4 filas en Bronze si Rojas aún no termina.

Para la defensa: lista de reglas de validación y por qué se separan los rechazados en vez de borrarlos.

---

### 4) Sebastián Salazar Díaz – Gold parte A + SCD0, SCD1, SCD2
**Archivos:** `sql/04_crear_dimensiones_gold.sql` (sección A), `sql/05_aplicar_scd0_scd1_scd2.sql`, `docs/reglas-scd.md` (parte SCD0/1/2).

Tareas:
- `04` sección A: crear `gold.DimCliente`, `gold.DimClienteSCD2` (y opcional `gold.AlertaSCD0`).
- `05`, leyendo de `stage.Cliente` del último lote:
  - **Nuevos** (no existen en Gold): insertar en `DimCliente` y en `DimClienteSCD2` con `EsActual=1`.
  - **SCD0** `fecha_registro`: si llega distinta, NO actualizar; registrar en alerta / mostrar en consulta.
  - **SCD1** `correo`, `nombre`: UPDATE directo en `DimCliente`.
  - **SCD2** `segmento`: si cambió, cerrar la fila actual (`FechaFin = fecha_actualizacion`, `EsActual = 0`) e insertar nueva versión.
- `docs/reglas-scd.md`: tabla atributo → SCD → justificación de negocio (SCD0/1/2).

Depende de: **Fabián** (datos en `stage.Cliente`) y **José** (estructura stage). Puede probar insertando 3–4 filas a mano en `stage.Cliente`.
**Coordinar con Kendall:** `04` es un solo archivo → Salazar escribe sección A arriba, Kendall sección B abajo. Ciudad SCD3 vive en `DimCliente` (tabla de Salazar) pero la lógica de ciudad la hace Kendall en `06`.

Para la defensa: caso SCD0 (llegó otra fecha_registro y no cambió), caso SCD1 (correo corregido), caso SCD2 (cliente con 2 versiones de segmento). Responde preguntas de cierre #1 y #2.

---

### 5) Kendall Rodríguez Saenz – Gold parte B + SCD3, SCD4, SCD6 + consultas de historial
**Archivos:** `sql/04_crear_dimensiones_gold.sql` (sección B), `sql/06_aplicar_scd3_scd4_scd6.sql`, `sql/07_consultas_verificacion.sql` (parte historial), `docs/reglas-scd.md` (parte SCD3/4/6).

Tareas:
- `04` sección B: crear `gold.HistClienteSCD4` y `gold.DimClienteSCD6`.
- `06`:
  - **SCD3** `ciudad` en `gold.DimCliente`: si cambió → `ciudad_anterior = ciudad_actual`, `ciudad_actual = nueva`.
  - **SCD4**: por cada cambio detectado (correo, ciudad, segmento) insertar fila en `HistClienteSCD4` (valor anterior, nuevo, fecha, lote). **Comparar contra Gold ANTES de que se sobrescriba** → ejecutar `06` justo después de `05` pero la detección de cambios de correo/segmento debe compararse con lo que había (ver nota abajo).
  - **SCD6** en `DimClienteSCD6`: si cambia segmento → nueva versión (como SCD2); si cambia ciudad → `ciudad_anterior` = la que había y `ciudad_actual` = nueva en **todas** las filas de ese cliente.
- En `07`: consultas de estado actual, historial SCD2 de un cliente, historial SCD4, vista SCD6, y "segmento de un cliente en una fecha pasada" (filtrando `FechaInicio <= fecha < FechaFin`).
- `docs/reglas-scd.md`: parte SCD3/4/6 y diferencia SCD2 vs SCD4 (pregunta de cierre #3).

> **Nota importante (Kendall ↔ Salazar):** como `05` sobrescribe correo antes de que corra `06`, para SCD4 conviene que Kendall compare `stage.Cliente` contra `gold.DimClienteSCD2` / `gold.DimClienteSCD6` (que no se sobrescriben igual), **o** que Salazar inserte en `HistClienteSCD4` desde `05` cuando hace el UPDATE de correo. Decídanlo entre ustedes dos en 2 minutos.

Depende de: **Salazar** (tabla `gold.DimCliente` para SCD3) y **Fabián** (stage). Puede probar con datos de prueba a mano.

Para la defensa: un caso SCD3 (ciudad actual y anterior), SCD4 (tabla historial), SCD6 (fila con las tres ideas a la vez).

---

## 3. Qué deben tener los CSV (para que la demo muestre todo)

**`clientes_lote_inicial.csv`** – unos 8–10 clientes válidos.

**`clientes_lote_posterior.csv`** – debe incluir al menos:

| Caso | Para demostrar |
|---|---|
| 2 clientes nuevos | inserción |
| 1 cliente con `correo` distinto | SCD1 + SCD4 |
| 1 cliente con `segmento` distinto | SCD2 + SCD6 + SCD4 |
| 1 cliente con `ciudad` distinta | SCD3 + SCD6 + SCD4 |
| 1 cliente con `fecha_registro` distinta | SCD0 (se detecta, no cambia) |
| 1 registro inválido (correo sin @, fecha mala o id vacío) | rechazo en Silver |
| 1 `id_cliente` duplicado | rechazo por duplicado |
| `fecha_actualizacion` posterior a la del lote inicial | fechas de vigencia SCD2 |

Ideal: que un mismo cliente cambie segmento **y** ciudad para mostrar SCD6 completo.

---

## 4. Plan de tiempo (≈ 1h45)

| Tiempo | Qué pasa |
|---|---|
| 0:00–0:05 | Todos leen la sección 1 (contrato). Nadie cambia nombres. |
| 0:05–0:20 | José termina `00` y `01` y hace push. Los demás ya escriben sus scripts con el contrato. |
| 0:20–1:00 | Cada uno termina su script y lo prueba (con datos a mano si hace falta). Docs en paralelo. |
| 1:00–1:20 | **Integración**: una sola máquina corre todo en orden (sección 1). Rojas anota en logs. |
| 1:20–1:35 | Corrida del lote posterior + re-ejecución (no duplica). Capturas a `entregables/evidencias/`. |
| 1:35–1:45 | Ensayo rápido de la defensa (cada uno 1–2 min de su parte). |

**Git:** cada uno toca solo sus archivos → casi no hay conflictos. Único archivo compartido: `04` (Salazar arriba, Kendall abajo) y `07` (José arriba, Kendall abajo) y `reglas-scd.md` (Salazar arriba, Kendall abajo). Hacer `pull` antes de `push`.

---

## 5. Dependencias (quién le pide a quién)

| Si necesitás… | Pedíselo a |
|---|---|
| Que existan la base y las tablas etl/bronze/stage | José |
| Que haya datos en Bronze / los CSV correctos | Rojas |
| Que haya datos limpios en `stage.Cliente` | Fabián |
| `gold.DimCliente` y `gold.DimClienteSCD2` | Salazar |
| `gold.HistClienteSCD4`, `gold.DimClienteSCD6`, consultas de historial | Kendall |
| Conteos entre capas y rechazados | José |
| Capturas y logs de las corridas | Rojas |

---

## 6. Respuestas cortas para las preguntas de cierre (estudiar todos)

1. **¿Qué se pierde si todo es SCD1?** Todo el historial: no se sabría qué segmento o ciudad tenía un cliente antes, y los reportes del pasado cambiarían retroactivamente.
2. **¿Segmento de un cliente en una fecha pasada?** Buscar en `gold.DimClienteSCD2` (o SCD6) la fila de ese `id_cliente` donde `FechaInicio <= fecha` y (`FechaFin` es NULL o `fecha < FechaFin`).
3. **SCD2 vs SCD4:** SCD2 guarda las versiones dentro de la misma dimensión (varias filas por cliente, con clave sustituta y vigencia). SCD4 deja la dimensión con una sola fila actual y manda los cambios a otra tabla histórica aparte → la dimensión queda más liviana.
4. **¿Cómo evitar cargar dos veces el mismo lote?** `etl.LoteCarga` registra cada archivo con su estado; antes de cargar se revisa si ese archivo ya está 'OK' y se aborta. Además, en Gold solo se aplican cambios cuando el valor realmente es distinto, así que un reproceso no crea versiones nuevas.
