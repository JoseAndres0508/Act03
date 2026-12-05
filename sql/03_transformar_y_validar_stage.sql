/* =====================================================================
   03_transformar_y_validar_stage.sql        (Silver: esquema stage)
   Responsable: Fabian Zamora Araya

   Toma las filas del ULTIMO lote de bronze.ClienteRaw y:
     1. Limpia: quita espacios/saltos de linea, vacios -> NULL, correo en minuscula.
     2. Valida: id numerico, campos obligatorios, correo con formato, fechas validas.
     3. Duplicados por id_cliente dentro del lote: se conserva el de
        fecha_actualizacion mas reciente; los demas -> rechazados ('DUPLICADO').
     4. Validos   -> stage.Cliente
        Invalidos -> stage.ClienteRechazado (valores originales + MotivoRechazo)
     5. Actualiza FilasStage y FilasRechazadas en etl.LoteCarga.

   Re-ejecutable: si el lote ya tiene filas en stage, se borran y se recalculan
   (Silver es derivado de Bronze; Bronze nunca se modifica).
   Si termina bien deja el lote en 'OK' (recupera un intento fallido);
   si algo falla aqui lo marca 'ERROR'.
   ===================================================================== */
USE Act03_Medallion;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

-- Limpiar temporales de una ejecucion anterior en la misma ventana de SSMS
DROP TABLE IF EXISTS #Limpio;
DROP TABLE IF EXISTS #Parsed;
DROP TABLE IF EXISTS #Eval;
DROP TABLE IF EXISTS #Rank;

/* Dejar en NULL para procesar el ultimo lote; o poner un LoteCargaId para reprocesar uno */
DECLARE @LoteCargaId INT = NULL;

IF @LoteCargaId IS NULL
    SELECT @LoteCargaId = MAX(LoteCargaId) FROM bronze.ClienteRaw;

IF @LoteCargaId IS NULL
    THROW 50001, 'No hay filas en bronze.ClienteRaw. Ejecute primero 02_cargar_archivos_a_bronze.sql', 1;

BEGIN TRY
    BEGIN TRANSACTION;

    -- Re-ejecucion segura: limpiar lo que este lote ya hubiera dejado en Silver
    DELETE FROM stage.Cliente           WHERE LoteCargaId = @LoteCargaId;
    DELETE FROM stage.ClienteRechazado  WHERE LoteCargaId = @LoteCargaId;

    /* ---------- 1. LIMPIEZA ----------
       Se quitan CR/LF/TAB (BULK INSERT con fin de linea Windows deja CHAR(13)
       pegado a la ultima columna) y el BOM (NCHAR(65279)) en la primera. */
    SELECT
        b.BronzeId,
        id_cliente          = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(REPLACE(b.id_cliente,          NCHAR(65279), N''), CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        nombre              = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.nombre,              CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        correo              = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.correo,              CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        ciudad              = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.ciudad,              CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        segmento            = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.segmento,            CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        fecha_registro      = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.fecha_registro,      CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N''),
        fecha_actualizacion = NULLIF(LTRIM(RTRIM(REPLACE(REPLACE(REPLACE(b.fecha_actualizacion, CHAR(13), N''), CHAR(10), N''), CHAR(9), N''))), N'')
    INTO #Limpio
    FROM bronze.ClienteRaw b
    WHERE b.LoteCargaId = @LoteCargaId;

    /* ---------- 2. VALIDACION ----------
       Se acumulan TODOS los motivos de cada fila (separados por '; '). */
    SELECT
        l.*,
        id_ok  = CASE WHEN l.id_cliente IS NOT NULL
                       AND l.id_cliente NOT LIKE N'%[^0-9]%'
                       AND LEN(l.id_cliente) <= 9
                       AND TRY_CONVERT(INT, l.id_cliente) > 0
                      THEN 1 ELSE 0 END,
        correo_ok = CASE WHEN l.correo LIKE N'%_@_%._%'
                          AND l.correo NOT LIKE N'% %'
                          AND l.correo NOT LIKE N'%@%@%'
                         THEN 1 ELSE 0 END,
        f_reg  = TRY_CONVERT(DATE, l.fecha_registro,      23),   -- 23 = YYYY-MM-DD
        f_act  = TRY_CONVERT(DATE, l.fecha_actualizacion, 23)
    INTO #Parsed
    FROM #Limpio l;

    SELECT
        p.*,
        Motivo = CONCAT(
            CASE WHEN p.id_cliente IS NULL THEN N'id_cliente vacio; '
                 WHEN p.id_ok = 0          THEN N'id_cliente no numerico; ' ELSE N'' END,
            CASE WHEN p.nombre   IS NULL   THEN N'nombre vacio; '   ELSE N'' END,
            CASE WHEN p.correo   IS NULL   THEN N'correo vacio; '
                 WHEN p.correo_ok = 0      THEN N'correo invalido (formato); ' ELSE N'' END,
            CASE WHEN p.ciudad   IS NULL   THEN N'ciudad vacia; '   ELSE N'' END,
            CASE WHEN p.segmento IS NULL   THEN N'segmento vacio; ' ELSE N'' END,
            CASE WHEN p.fecha_registro IS NULL THEN N'fecha_registro vacia; '
                 WHEN p.f_reg IS NULL          THEN N'fecha_registro invalida (esperado YYYY-MM-DD); ' ELSE N'' END,
            CASE WHEN p.fecha_actualizacion IS NULL THEN N'fecha_actualizacion vacia; '
                 WHEN p.f_act IS NULL               THEN N'fecha_actualizacion invalida (esperado YYYY-MM-DD); ' ELSE N'' END
        )
    INTO #Eval
    FROM #Parsed p;

    -- quitar el '; ' final (LEN ignora el espacio final, asi que LEN-1 elimina el ';').
    -- Motivo vacio = fila valida.
    UPDATE #Eval
    SET Motivo = LEFT(Motivo, LEN(Motivo) - 1)
    WHERE Motivo <> N'';

    /* ---------- 3. DUPLICADOS (solo entre filas validas) ----------
       Gana la fecha_actualizacion mas reciente; si empatan, la fila mas tardia del archivo. */
    SELECT
        e.BronzeId,
        rn = ROW_NUMBER() OVER (PARTITION BY TRY_CONVERT(INT, e.id_cliente)
                                ORDER BY e.f_act DESC, e.BronzeId DESC)
    INTO #Rank
    FROM #Eval e
    WHERE e.Motivo = N'';

    UPDATE e
    SET Motivo = N'DUPLICADO: id_cliente repetido en el lote; se conserva la fila con fecha_actualizacion mas reciente'
    FROM #Eval e
    JOIN #Rank r ON r.BronzeId = e.BronzeId
    WHERE r.rn > 1;

    /* ---------- 4. SALIDAS ---------- */
    INSERT INTO stage.Cliente
        (id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion, LoteCargaId)
    SELECT TRY_CONVERT(INT, e.id_cliente), e.nombre, LOWER(e.correo), e.ciudad, e.segmento,
           e.f_reg, e.f_act, @LoteCargaId
    FROM #Eval e
    WHERE e.Motivo = N'';

    -- Los rechazados conservan los valores ORIGINALES de Bronze (para poder revisarlos)
    INSERT INTO stage.ClienteRechazado
        (id_cliente, nombre, correo, ciudad, segmento, fecha_registro, fecha_actualizacion,
         LoteCargaId, MotivoRechazo)
    SELECT b.id_cliente, b.nombre, b.correo, b.ciudad, b.segmento,
           b.fecha_registro, b.fecha_actualizacion, @LoteCargaId, e.Motivo
    FROM #Eval e
    JOIN bronze.ClienteRaw b ON b.BronzeId = e.BronzeId
    WHERE e.Motivo <> N'';

    /* ---------- 5. CONTEOS EN etl.LoteCarga + control de cuadre ---------- */
    DECLARE @Bronze INT, @Stage INT, @Rech INT;
    SELECT @Bronze = COUNT(*) FROM bronze.ClienteRaw          WHERE LoteCargaId = @LoteCargaId;
    SELECT @Stage  = COUNT(*) FROM stage.Cliente              WHERE LoteCargaId = @LoteCargaId;
    SELECT @Rech   = COUNT(*) FROM stage.ClienteRechazado     WHERE LoteCargaId = @LoteCargaId;

    IF @Bronze <> @Stage + @Rech
        THROW 50002, 'Los conteos no cuadran: Bronze <> Stage + Rechazadas', 1;

    UPDATE etl.LoteCarga
    SET FilasStage = @Stage, FilasRechazadas = @Rech,
        Estado = 'OK', FechaFin = SYSDATETIME()   -- si un intento anterior de 03 lo dejo en ERROR, se recupera
    WHERE LoteCargaId = @LoteCargaId;

    COMMIT TRANSACTION;

    /* ---------- Resultado ---------- */
    SELECT LoteCargaId, NombreArchivo, Estado, FilasBronze, FilasStage, FilasRechazadas,
           CuadreOK = CASE WHEN @Bronze = @Stage + @Rech THEN 'SI' ELSE 'NO' END
    FROM etl.LoteCarga WHERE LoteCargaId = @LoteCargaId;

    SELECT * FROM stage.Cliente          WHERE LoteCargaId = @LoteCargaId ORDER BY id_cliente;
    SELECT * FROM stage.ClienteRechazado WHERE LoteCargaId = @LoteCargaId ORDER BY RechazoId;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;

    UPDATE etl.LoteCarga
    SET Estado = 'ERROR', FechaFin = SYSDATETIME()
    WHERE LoteCargaId = @LoteCargaId;

    THROW;
END CATCH;
GO
