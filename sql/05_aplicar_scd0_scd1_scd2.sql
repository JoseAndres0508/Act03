/* =====================================================================
   05_aplicar_scd0_scd1_scd2.sql        (Gold)
   Responsable: Sebastian Salazar Diaz

   Lee stage.Cliente del ULTIMO lote y aplica:
     - Nuevos : insert en gold.DimCliente y gold.DimClienteSCD2 (EsActual = 1).
     - SCD0   : fecha_registro distinta -> NO se modifica; queda en gold.AlertaSCD0.
     - SCD1   : nombre / correo distintos -> UPDATE directo en gold.DimCliente.
                El cambio de correo ademas se registra en gold.HistClienteSCD4
                (SCD4), con los valores leidos ANTES de sobrescribir.
     - SCD2   : segmento distinto -> se cierra la version vigente
                (FechaFin = fecha_actualizacion, EsActual = 0) y se inserta otra.

   NO toca ciudad_actual / ciudad_anterior de clientes existentes (SCD3 -> script 06).

   Re-ejecutable: todo se condiciona a "valor realmente distinto", por lo que
   reprocesar el mismo lote no crea versiones, alertas ni historial duplicado.
   Requiere: scripts 01-04 (incluida la seccion B de 04: gold.HistClienteSCD4).
   ===================================================================== */
USE Act03_Medallion;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Limpiar temporales de una ejecucion anterior en la misma ventana de SSMS
DROP TABLE IF EXISTS #S;
DROP TABLE IF EXISTS #CambioSeg;
DROP TABLE IF EXISTS #Scd1;
SET QUOTED_IDENTIFIER ON;  -- requerido para escribir en tablas con indice filtrado

/* Dejar en NULL para procesar el ultimo lote de Silver */
DECLARE @LoteCargaId INT = NULL;

IF @LoteCargaId IS NULL
    SELECT @LoteCargaId = MAX(LoteCargaId) FROM stage.Cliente;

IF @LoteCargaId IS NULL
    THROW 50003, 'No hay filas en stage.Cliente. Ejecute primero 03_transformar_y_validar_stage.sql', 1;

IF OBJECT_ID('gold.DimCliente') IS NULL OR OBJECT_ID('gold.DimClienteSCD2') IS NULL
    THROW 50004, 'Faltan tablas Gold. Ejecute primero 04_crear_dimensiones_gold.sql', 1;

IF OBJECT_ID('gold.HistClienteSCD4') IS NULL
    THROW 50005, 'Falta gold.HistClienteSCD4 (seccion B de 04). Se necesita para registrar los cambios de correo.', 1;

-- Un lote anterior al ya aplicado revertiria datos mas nuevos
IF EXISTS (SELECT 1 FROM gold.DimCliente     WHERE LoteCargaId > @LoteCargaId)
OR EXISTS (SELECT 1 FROM gold.DimClienteSCD2 WHERE LoteCargaId > @LoteCargaId)
    THROW 50006, 'Gold ya tiene datos de un lote posterior a este. No se reprocesan lotes antiguos.', 1;

DECLARE @Nuevos INT = 0, @Scd0 INT = 0, @Scd1 INT = 0, @Correos INT = 0,
        @Scd2 INT = 0, @Scd2Omitidos INT = 0;

BEGIN TRY
    BEGIN TRANSACTION;

    SELECT * INTO #S FROM stage.Cliente WHERE LoteCargaId = @LoteCargaId;

    /* ---------- 1. NUEVOS ---------- */
    INSERT INTO gold.DimCliente
        (id_cliente, nombre, correo, fecha_registro, ciudad_actual, ciudad_anterior,
         FechaUltimaActualizacion, LoteCargaId)
    SELECT s.id_cliente, s.nombre, s.correo, s.fecha_registro, s.ciudad, NULL,
           s.fecha_actualizacion, @LoteCargaId
    FROM #S s
    WHERE NOT EXISTS (SELECT 1 FROM gold.DimCliente d WHERE d.id_cliente = s.id_cliente);
    SET @Nuevos = @@ROWCOUNT;

    -- Version inicial de segmento para todo cliente que aun no tenga ninguna
    INSERT INTO gold.DimClienteSCD2
        (id_cliente, segmento, FechaInicio, FechaFin, EsActual, LoteCargaId)
    SELECT s.id_cliente, s.segmento, s.fecha_actualizacion, '9999-12-31', 1, @LoteCargaId
    FROM #S s
    WHERE NOT EXISTS (SELECT 1 FROM gold.DimClienteSCD2 v WHERE v.id_cliente = s.id_cliente);

    /* ---------- 2. SCD0: fecha_registro (se reporta, no se cambia) ---------- */
    INSERT INTO gold.AlertaSCD0 (id_cliente, ValorGuardado, ValorRecibido, LoteCargaId)
    SELECT s.id_cliente, d.fecha_registro, s.fecha_registro, @LoteCargaId
    FROM #S s
    JOIN gold.DimCliente d ON d.id_cliente = s.id_cliente
    WHERE d.fecha_registro <> s.fecha_registro
      AND NOT EXISTS (SELECT 1 FROM gold.AlertaSCD0 a
                      WHERE a.id_cliente = s.id_cliente
                        AND a.LoteCargaId = @LoteCargaId
                        AND a.ValorRecibido = s.fecha_registro);
    SET @Scd0 = @@ROWCOUNT;

    /* ---------- 3. SCD2: segmento ----------
       Solo si la fecha del cambio no es anterior al inicio de la version vigente. */
    SELECT s.id_cliente, s.segmento, s.fecha_actualizacion, v.ClienteSK, v.FechaInicio
    INTO #CambioSeg
    FROM #S s
    JOIN gold.DimClienteSCD2 v ON v.id_cliente = s.id_cliente AND v.EsActual = 1
    WHERE v.segmento <> s.segmento;

    SELECT @Scd2Omitidos = COUNT(*) FROM #CambioSeg WHERE fecha_actualizacion < FechaInicio;
    DELETE FROM #CambioSeg WHERE fecha_actualizacion < FechaInicio;

    UPDATE v
    SET FechaFin = c.fecha_actualizacion, EsActual = 0
    FROM gold.DimClienteSCD2 v
    JOIN #CambioSeg c ON c.ClienteSK = v.ClienteSK;

    INSERT INTO gold.DimClienteSCD2
        (id_cliente, segmento, FechaInicio, FechaFin, EsActual, LoteCargaId)
    SELECT c.id_cliente, c.segmento, c.fecha_actualizacion, '9999-12-31', 1, @LoteCargaId
    FROM #CambioSeg c;
    SET @Scd2 = @@ROWCOUNT;

    /* ---------- 4. SCD1: nombre y correo ----------
       OUTPUT a temporal (no directo a Hist) para no depender de FKs/triggers de esa tabla. */
    CREATE TABLE #Scd1 (
        id_cliente INT, correo_anterior NVARCHAR(200), correo_nuevo NVARCHAR(200),
        fecha_cambio DATE
    );

    UPDATE d
    SET nombre = s.nombre,
        correo = s.correo,
        FechaUltimaActualizacion = s.fecha_actualizacion,
        LoteCargaId = @LoteCargaId
    OUTPUT inserted.id_cliente, deleted.correo, inserted.correo, inserted.FechaUltimaActualizacion
    INTO #Scd1 (id_cliente, correo_anterior, correo_nuevo, fecha_cambio)
    FROM gold.DimCliente d
    JOIN #S s ON s.id_cliente = d.id_cliente
    WHERE d.nombre <> s.nombre OR d.correo <> s.correo;
    SET @Scd1 = @@ROWCOUNT;

    /* ---------- 5. SCD4: historial de correo (valor anterior vs nuevo) ---------- */
    INSERT INTO gold.HistClienteSCD4
        (id_cliente, Atributo, ValorAnterior, ValorNuevo, FechaCambio, LoteCargaId)
    SELECT id_cliente, 'correo', correo_anterior, correo_nuevo, fecha_cambio, @LoteCargaId
    FROM #Scd1
    WHERE correo_anterior <> correo_nuevo;
    SET @Correos = @@ROWCOUNT;

    COMMIT TRANSACTION;

    /* ---------- Resultado ---------- */
    SELECT LoteCargaId = @LoteCargaId,
           ClientesNuevos = @Nuevos,
           AlertasSCD0 = @Scd0,
           ActualizadosSCD1 = @Scd1,
           CorreosEnHistSCD4 = @Correos,
           VersionesSCD2 = @Scd2,
           SCD2OmitidosPorFecha = @Scd2Omitidos;

    SELECT * FROM gold.AlertaSCD0 WHERE LoteCargaId = @LoteCargaId ORDER BY id_cliente;

    SELECT v.* FROM gold.DimClienteSCD2 v
    WHERE v.id_cliente IN (SELECT id_cliente FROM gold.DimClienteSCD2
                           GROUP BY id_cliente HAVING COUNT(*) > 1)
    ORDER BY v.id_cliente, v.FechaInicio;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;
GO
