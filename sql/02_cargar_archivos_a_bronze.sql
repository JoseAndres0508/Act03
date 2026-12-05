/* 02_cargar_archivos_a_bronze.sql
   Responsable: Sebastián Rojas Hernández
   Registra el lote en etl.LoteCarga y copia el CSV, sin cambios, a bronze.ClienteRaw.
   Ejecutar una vez por archivo: cambiar @NombreArchivo (lote inicial o posterior).
   Si el archivo ya tiene un lote en estado OK no se vuelve a cargar (reproceso seguro).
   @RutaCarpeta debe ser accesible para el servicio de SQL Server, no solo para SSMS. */
USE Act03_Medallion;
GO

DECLARE @RutaCarpeta   NVARCHAR(260) = N'C:\dev\base de datos\Act03\data\source\';
--DECLARE @NombreArchivo NVARCHAR(260) = N'clientes_lote_inicial.csv';   -- o clientes_lote_posterior.csv
DECLARE @NombreArchivo NVARCHAR(260) = N'clientes_lote_posterior.csv';
DECLARE @RutaCompleta  NVARCHAR(520) = @RutaCarpeta + @NombreArchivo;
DECLARE @LoteCargaId   INT;
DECLARE @Filas         INT;
DECLARE @Sql           NVARCHAR(MAX);

/* 0. Control anti-reproceso: un archivo que ya tiene un lote OK no se vuelve a cargar */
IF EXISTS (SELECT 1 FROM etl.LoteCarga
           WHERE NombreArchivo = @NombreArchivo AND Estado = 'OK')
BEGIN
    PRINT CONCAT('El archivo ', @NombreArchivo, ' ya fue cargado (lote OK). No se vuelve a cargar.');
    RETURN;
END;

/* 1. Registrar el lote */
INSERT INTO etl.LoteCarga (NombreArchivo, Estado)
VALUES (@NombreArchivo, 'EN PROCESO');
SET @LoteCargaId = CAST(SCOPE_IDENTITY() AS INT);

BEGIN TRY
    /* 2. Leer el CSV tal cual, todo como texto */
    CREATE TABLE #ClienteCsv (
        id_cliente           NVARCHAR(100) NULL,
        nombre               NVARCHAR(200) NULL,
        correo               NVARCHAR(200) NULL,
        ciudad               NVARCHAR(100) NULL,
        segmento             NVARCHAR(100) NULL,
        fecha_registro       NVARCHAR(50)  NULL,
        fecha_actualizacion  NVARCHAR(50)  NULL
    );

    -- BULK INSERT no acepta la ruta en una variable: se arma la instrucción
    SET @Sql = N'
    BULK INSERT #ClienteCsv
    FROM ''' + REPLACE(@RutaCompleta, '''', '''''') + N'''
    WITH (FIRSTROW = 2,            -- salta el encabezado
          FIELDTERMINATOR = '','',
          ROWTERMINATOR = ''0x0d0a'',
          CODEPAGE = ''65001'',    -- UTF-8: conserva las tildes
          TABLOCK);';
    EXEC sys.sp_executesql @Sql;

    /* 3. Copiar a Bronze con los datos del lote (no se modifica nada del archivo) */
    INSERT INTO bronze.ClienteRaw (id_cliente, nombre, correo, ciudad, segmento,
                                   fecha_registro, fecha_actualizacion,
                                   LoteCargaId, ArchivoOrigen)
    SELECT id_cliente, nombre, correo, ciudad, segmento,
           fecha_registro, fecha_actualizacion,
           @LoteCargaId, @NombreArchivo
    FROM #ClienteCsv;
    SET @Filas = @@ROWCOUNT;

    /* 4. Cerrar el lote: conteo de Bronze y estado OK (03 completa FilasStage y FilasRechazadas) */
    UPDATE etl.LoteCarga
       SET FilasBronze = @Filas,
           Estado      = 'OK',
           FechaFin    = SYSDATETIME()
     WHERE LoteCargaId = @LoteCargaId;

    DROP TABLE #ClienteCsv;
    PRINT CONCAT('Lote ', @LoteCargaId, ': ', @Filas, ' filas cargadas a bronze.ClienteRaw desde ', @NombreArchivo);
END TRY
BEGIN CATCH
    /* Si falla la lectura del archivo, el lote queda en ERROR y se puede reintentar */
    UPDATE etl.LoteCarga
       SET Estado   = 'ERROR',
           FechaFin = SYSDATETIME()
     WHERE LoteCargaId = @LoteCargaId;
    IF OBJECT_ID('tempdb..#ClienteCsv') IS NOT NULL DROP TABLE #ClienteCsv;
    THROW;
END CATCH;
GO

-- Verificación
SELECT * FROM etl.LoteCarga ORDER BY LoteCargaId;
SELECT LoteCargaId, COUNT(*) AS FilasBronze
FROM bronze.ClienteRaw GROUP BY LoteCargaId ORDER BY LoteCargaId;
GO
