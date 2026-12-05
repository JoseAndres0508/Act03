/* =====================================================================
   06_aplicar_scd3_scd4_scd6.sql
   Responsable: Kendall Rodriguez Saenz

   Se ejecuta DESPUES de 05, sobre el mismo lote (el ultimo de stage.Cliente).

     - SCD3 : ciudad distinta -> gold.DimCliente
              ciudad_anterior = ciudad_actual, ciudad_actual = ciudad nueva.
     - SCD4 : cada cambio de ciudad y de segmento se registra en gold.HistClienteSCD4.
              (El cambio de correo ya lo registro 05 al sobrescribirlo.)
     - SCD6 : gold.DimClienteSCD6
                ciudad distinta   -> ciudad_actual (nueva) y ciudad_anterior (la que
                                     habia) en TODAS las versiones del cliente.
                segmento distinto -> se cierra la version vigente y se inserta otra
                                     (copia la ciudad ya actualizada).

   Como se detecta cada cambio (sin depender de lo que 05 ya sobrescribio):
     ciudad   -> stage vs gold.DimCliente.ciudad_actual   (05 nunca la toca)
     segmento -> stage vs la version vigente de gold.DimClienteSCD6 (05 solo toca SCD2)

   Re-ejecutable: todo se condiciona a "valor realmente distinto".
   Requiere: 01-04 y haber corrido 05 para este lote.
   ===================================================================== */
USE Act03_Medallion;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Limpiar temporales de una ejecucion anterior en la misma ventana de SSMS
DROP TABLE IF EXISTS #S;
DROP TABLE IF EXISTS #CambioCiudad;
DROP TABLE IF EXISTS #CambioSeg;
SET QUOTED_IDENTIFIER ON;  -- requerido para escribir en tablas con indice filtrado

/* Dejar en NULL para procesar el ultimo lote de Silver */
DECLARE @LoteCargaId INT = NULL;

IF @LoteCargaId IS NULL
    SELECT @LoteCargaId = MAX(LoteCargaId) FROM stage.Cliente;

IF @LoteCargaId IS NULL
    THROW 50007, 'No hay filas en stage.Cliente. Ejecute primero 03_transformar_y_validar_stage.sql', 1;

IF OBJECT_ID('gold.DimCliente') IS NULL OR OBJECT_ID('gold.HistClienteSCD4') IS NULL
   OR OBJECT_ID('gold.DimClienteSCD6') IS NULL
    THROW 50008, 'Faltan tablas Gold. Ejecute primero 04_crear_dimensiones_gold.sql (secciones A y B)', 1;

IF EXISTS (SELECT 1 FROM stage.Cliente s
           WHERE s.LoteCargaId = @LoteCargaId
             AND NOT EXISTS (SELECT 1 FROM gold.DimCliente d WHERE d.id_cliente = s.id_cliente))
    THROW 50009, 'Hay clientes del lote que aun no estan en gold.DimCliente. Ejecute primero 05_aplicar_scd0_scd1_scd2.sql', 1;

-- Un lote anterior al ya aplicado revertiria datos mas nuevos
IF EXISTS (SELECT 1 FROM gold.DimClienteSCD6 WHERE LoteCargaId > @LoteCargaId)
OR EXISTS (SELECT 1 FROM gold.HistClienteSCD4 WHERE LoteCargaId > @LoteCargaId AND Atributo <> 'correo')
    THROW 50010, 'Gold ya tiene datos de un lote posterior a este. No se reprocesan lotes antiguos.', 1;

DECLARE @Scd6Nuevos INT = 0, @Ciudad INT = 0, @Scd6Ciudad INT = 0,
        @Segmento INT = 0, @Scd6Omitidos INT = 0, @HistCiudad INT = 0, @HistSegmento INT = 0;

BEGIN TRY
    BEGIN TRANSACTION;

    SELECT * INTO #S FROM stage.Cliente WHERE LoteCargaId = @LoteCargaId;

    /* ---------- 1. SCD6: version inicial de clientes que aun no la tienen ---------- */
    INSERT INTO gold.DimClienteSCD6
        (id_cliente, segmento, ciudad_actual, ciudad_anterior, FechaInicio, FechaFin, EsActual, LoteCargaId)
    SELECT s.id_cliente, s.segmento, d.ciudad_actual, d.ciudad_anterior,
           s.fecha_actualizacion, '9999-12-31', 1, @LoteCargaId
    FROM #S s
    JOIN gold.DimCliente d ON d.id_cliente = s.id_cliente
    WHERE NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD6 v WHERE v.id_cliente = s.id_cliente);
    SET @Scd6Nuevos = @@ROWCOUNT;

    /* ---------- 2. CAMBIOS DE CIUDAD (se detectan UNA vez, antes de sobrescribir) ---------- */
    SELECT s.id_cliente, ciudad_anterior = d.ciudad_actual, ciudad_nueva = s.ciudad,
           s.fecha_actualizacion
    INTO #CambioCiudad
    FROM #S s
    JOIN gold.DimCliente d ON d.id_cliente = s.id_cliente
    WHERE d.ciudad_actual <> s.ciudad;

    UPDATE d
    SET ciudad_anterior = c.ciudad_anterior,
        ciudad_actual   = c.ciudad_nueva,
        FechaUltimaActualizacion = c.fecha_actualizacion,
        LoteCargaId = @LoteCargaId
    FROM gold.DimCliente d
    JOIN #CambioCiudad c ON c.id_cliente = d.id_cliente;
    SET @Ciudad = @@ROWCOUNT;

    /* SCD6 (partes 1 y 3): ciudad en TODAS las versiones del cliente */
    UPDATE v
    SET ciudad_anterior = c.ciudad_anterior,
        ciudad_actual   = c.ciudad_nueva
    FROM gold.DimClienteSCD6 v
    JOIN #CambioCiudad c ON c.id_cliente = v.id_cliente;
    SET @Scd6Ciudad = @@ROWCOUNT;

    INSERT INTO gold.HistClienteSCD4
        (id_cliente, Atributo, ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId)
    SELECT id_cliente, 'ciudad', ciudad_anterior, ciudad_nueva, fecha_actualizacion, @LoteCargaId
    FROM #CambioCiudad;
    SET @HistCiudad = @@ROWCOUNT;

    /* ---------- 3. CAMBIOS DE SEGMENTO (contra la version vigente de SCD6) ---------- */
    SELECT s.id_cliente, segmento_anterior = v.segmento, segmento_nuevo = s.segmento,
           s.fecha_actualizacion, v.ClienteSK, v.FechaInicio,
           v.ciudad_actual, v.ciudad_anterior       -- ya con la ciudad actualizada (paso 2)
    INTO #CambioSeg
    FROM #S s
    JOIN gold.DimClienteSCD6 v ON v.id_cliente = s.id_cliente AND v.EsActual = 1
    WHERE v.segmento <> s.segmento;

    -- Una fecha anterior al inicio de la version vigente dejaria vigencias invertidas
    SELECT @Scd6Omitidos = COUNT(*) FROM #CambioSeg WHERE fecha_actualizacion < FechaInicio;
    DELETE FROM #CambioSeg WHERE fecha_actualizacion < FechaInicio;

    UPDATE v
    SET FechaFin = c.fecha_actualizacion, EsActual = 0
    FROM gold.DimClienteSCD6 v
    JOIN #CambioSeg c ON c.ClienteSK = v.ClienteSK;

    INSERT INTO gold.DimClienteSCD6
        (id_cliente, segmento, ciudad_actual, ciudad_anterior, FechaInicio, FechaFin, EsActual, LoteCargaId)
    SELECT c.id_cliente, c.segmento_nuevo, c.ciudad_actual, c.ciudad_anterior,
           c.fecha_actualizacion, '9999-12-31', 1, @LoteCargaId
    FROM #CambioSeg c;
    SET @Segmento = @@ROWCOUNT;

    INSERT INTO gold.HistClienteSCD4
        (id_cliente, Atributo, ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId)
    SELECT id_cliente, 'segmento', segmento_anterior, segmento_nuevo, fecha_actualizacion, @LoteCargaId
    FROM #CambioSeg;
    SET @HistSegmento = @@ROWCOUNT;

    COMMIT TRANSACTION;

    SELECT LoteCargaId = @LoteCargaId,
           SCD6Nuevos = @Scd6Nuevos,
           CiudadesSCD3 = @Ciudad,
           FilasSCD6ConCiudadActualizada = @Scd6Ciudad,
           VersionesSCD6PorSegmento = @Segmento,
           HistCiudad = @HistCiudad,
           HistSegmento = @HistSegmento,
           SCD6OmitidosPorFecha = @Scd6Omitidos;

    SELECT * FROM gold.HistClienteSCD4 WHERE LoteCargaId = @LoteCargaId ORDER BY HistId;

    SELECT v.* FROM gold.DimClienteSCD6 v
    WHERE v.id_cliente IN (SELECT id_cliente FROM gold.DimClienteSCD6
                           GROUP BY id_cliente HAVING COUNT(*) > 1)
       OR v.ciudad_anterior IS NOT NULL
    ORDER BY v.id_cliente, v.FechaInicio;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
