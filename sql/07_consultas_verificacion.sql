/* =====================================================================
   07_consultas_verificacion.sql
   Parte 1 (conteos entre capas y rechazados): Jose Andres Ortiz Marin
   Parte 2 (estado actual e historial SCD):     Kendall Rodriguez Saenz
   Solo lectura: se puede ejecutar despues de cada carga.
   ===================================================================== */
USE Act03_Medallion;
GO

/* ===================== PARTE 1 (Jose): conteos y rechazados ===================== */

/* 1.1 Lotes registrados y cuadre Bronze = Stage + Rechazados */
SELECT LoteCargaId, NombreArchivo, Estado, FechaInicio, FechaFin,
       FilasBronze, FilasStage, FilasRechazadas,
       CuadreOK = CASE WHEN FilasBronze = ISNULL(FilasStage,0) + ISNULL(FilasRechazadas,0)
                       THEN 'SI' ELSE 'NO' END
FROM etl.LoteCarga
ORDER BY LoteCargaId;

/* 1.2 Conteo real por capa y lote (contado en las tablas, no en LoteCarga) */
SELECT l.LoteCargaId, l.NombreArchivo,
       Bronze       = (SELECT COUNT(*) FROM bronze.ClienteRaw      b WHERE b.LoteCargaId = l.LoteCargaId),
       Stage        = (SELECT COUNT(*) FROM stage.Cliente          s WHERE s.LoteCargaId = l.LoteCargaId),
       Rechazados   = (SELECT COUNT(*) FROM stage.ClienteRechazado r WHERE r.LoteCargaId = l.LoteCargaId),
       SCD2_Nuevas  = (SELECT COUNT(*) FROM gold.DimClienteSCD2    v WHERE v.LoteCargaId = l.LoteCargaId),
       SCD6_Nuevas  = (SELECT COUNT(*) FROM gold.DimClienteSCD6    v WHERE v.LoteCargaId = l.LoteCargaId),
       Hist_SCD4    = (SELECT COUNT(*) FROM gold.HistClienteSCD4   h WHERE h.LoteCargaId = l.LoteCargaId),
       Alertas_SCD0 = (SELECT COUNT(*) FROM gold.AlertaSCD0        a WHERE a.LoteCargaId = l.LoteCargaId)
FROM etl.LoteCarga l
ORDER BY l.LoteCargaId;

/* 1.3 Totales en Gold */
SELECT Tabla = 'gold.DimCliente', Filas = COUNT(*), Vigentes = COUNT(*) FROM gold.DimCliente
UNION ALL
SELECT 'gold.DimClienteSCD2', COUNT(*), SUM(CAST(EsActual AS INT)) FROM gold.DimClienteSCD2
UNION ALL
SELECT 'gold.DimClienteSCD6', COUNT(*), SUM(CAST(EsActual AS INT)) FROM gold.DimClienteSCD6
UNION ALL
SELECT 'gold.HistClienteSCD4', COUNT(*), NULL FROM gold.HistClienteSCD4;

/* 1.4 Registros rechazados en Silver con su motivo */
SELECT r.LoteCargaId, l.NombreArchivo, r.id_cliente, r.nombre, r.correo,
       r.segmento, r.fecha_registro, r.MotivoRechazo
FROM stage.ClienteRechazado r
JOIN etl.LoteCarga l ON l.LoteCargaId = r.LoteCargaId
ORDER BY r.LoteCargaId, r.RechazoId;

/* 1.5 Controles de integridad: todas deben devolver 0 filas */
-- a) Clientes duplicados dentro de un mismo lote en Stage
SELECT 'Duplicado en stage' AS Problema, LoteCargaId, id_cliente, COUNT(*) AS Veces
FROM stage.Cliente
GROUP BY LoteCargaId, id_cliente
HAVING COUNT(*) > 1;

-- b) Clientes con mas de una version vigente (SCD2 / SCD6)
SELECT 'Mas de una vigente SCD2' AS Problema, id_cliente FROM gold.DimClienteSCD2
WHERE EsActual = 1 GROUP BY id_cliente HAVING COUNT(*) > 1
UNION ALL
SELECT 'Mas de una vigente SCD6', id_cliente FROM gold.DimClienteSCD6
WHERE EsActual = 1 GROUP BY id_cliente HAVING COUNT(*) > 1;

-- c) Clientes de DimCliente sin version vigente en SCD2 o SCD6
SELECT 'Sin vigente en SCD2/SCD6' AS Problema, d.id_cliente
FROM gold.DimCliente d
WHERE NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD2 v WHERE v.id_cliente = d.id_cliente AND v.EsActual = 1)
   OR NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD6 v WHERE v.id_cliente = d.id_cliente AND v.EsActual = 1);

-- d) Archivos cargados mas de una vez con estado OK (el reproceso no debe duplicar)
SELECT 'Archivo cargado 2 veces' AS Problema, NombreArchivo, COUNT(*) AS Lotes
FROM etl.LoteCarga
WHERE Estado = 'OK'
GROUP BY NombreArchivo
HAVING COUNT(*) > 1;
GO

/* ===================== PARTE 2 (Kendall): estado actual e historial SCD ===================== */

DECLARE @id_cliente INT  = 5;
DECLARE @fecha      DATE = '2026-12-01';

/* 2.1 Estado actual: SCD0/SCD1 + SCD3 (DimCliente) + segmento vigente (SCD2) */
SELECT d.id_cliente, d.nombre, d.correo, d.fecha_registro,
       v.segmento AS segmento_actual,
       d.ciudad_actual, d.ciudad_anterior, d.FechaUltimaActualizacion
FROM gold.DimCliente d
JOIN gold.DimClienteSCD2 v ON v.id_cliente = d.id_cliente AND v.EsActual = 1
ORDER BY d.id_cliente;

/* 2.2 SCD0: cambios de fecha_registro detectados y NO aplicados */
SELECT a.id_cliente, a.ValorGuardado, a.ValorRecibido, a.LoteCargaId, a.Fecha
FROM gold.AlertaSCD0 a
ORDER BY a.AlertaId;

/* 2.3 Historial SCD2 de un cliente (versiones de segmento) */
SELECT ClienteSK, id_cliente, segmento, FechaInicio, FechaFin, EsActual, LoteCargaId
FROM gold.DimClienteSCD2
WHERE id_cliente = @id_cliente
ORDER BY FechaInicio;

/* 2.4 Historial SCD4: todos los cambios (correo, ciudad, segmento) */
SELECT HistId, id_cliente, Atributo, ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId
FROM gold.HistClienteSCD4
ORDER BY HistId;

/* 2.5 Vista SCD6: versiones por segmento + ciudad actual + ciudad anterior
       (clientes con mas de una version o con cambio de ciudad) */
SELECT ClienteSK, id_cliente, segmento, ciudad_actual, ciudad_anterior,
       FechaInicio, FechaFin, EsActual
FROM gold.DimClienteSCD6
WHERE id_cliente IN (SELECT id_cliente FROM gold.DimClienteSCD6
                     GROUP BY id_cliente HAVING COUNT(*) > 1)
   OR ciudad_anterior IS NOT NULL
ORDER BY id_cliente, FechaInicio;

/* 2.6 Segmento de un cliente en una fecha pasada (SCD2).
       Vigencia: FechaInicio <= fecha < FechaFin (FechaFin = 9999-12-31 si sigue vigente). */
SELECT id_cliente, segmento, FechaInicio, FechaFin
FROM gold.DimClienteSCD2
WHERE id_cliente = @id_cliente
  AND FechaInicio <= @fecha AND @fecha < FechaFin;

/* 2.7 Lo mismo con SCD6 (ademas devuelve la ciudad actual y la anterior) */
SELECT id_cliente, segmento, ciudad_actual, ciudad_anterior, FechaInicio, FechaFin
FROM gold.DimClienteSCD6
WHERE id_cliente = @id_cliente
  AND FechaInicio <= @fecha AND @fecha < FechaFin;
GO
