/* =====================================================================
   07_consultas_verificacion.sql
   Parte 1 (conteos entre capas y rechazados): Jose Andres Ortiz Marin
   Parte 2 (estado actual e historial SCD):     Kendall Rodriguez Saenz
   Solo lectura: se puede ejecutar despues de cada carga.
   ===================================================================== */
USE Act03_Medallion;
GO

/* ===================== PARTE 1 (Jose): conteos y rechazados ===================== */
-- (pendiente)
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
