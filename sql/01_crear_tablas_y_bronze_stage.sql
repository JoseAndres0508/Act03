
USE Act03_Medallion;
GO

/* ===== CONTROL: registro de cada lote cargado ===== */
IF OBJECT_ID('etl.LoteCarga') IS NULL
CREATE TABLE etl.LoteCarga (
    LoteCargaId      INT IDENTITY(1,1) PRIMARY KEY,
    NombreArchivo    NVARCHAR(260) NOT NULL,
    FechaInicio      DATETIME2     NOT NULL DEFAULT SYSDATETIME(),
    FechaFin         DATETIME2     NULL,
    Estado           VARCHAR(20)   NOT NULL DEFAULT 'EN PROCESO'
                    CHECK (Estado IN ('EN PROCESO','OK','ERROR')),
    FilasBronze      INT NULL,
    FilasStage       INT NULL,
    FilasRechazadas  INT NULL
);
GO

/* ===== BRONZE: copia cruda, todo como texto ===== */
IF OBJECT_ID('bronze.ClienteRaw') IS NULL
CREATE TABLE bronze.ClienteRaw (
    BronzeId             INT IDENTITY(1,1) PRIMARY KEY,
    id_cliente           NVARCHAR(100) NULL,
    nombre               NVARCHAR(200) NULL,
    correo               NVARCHAR(200) NULL,
    ciudad               NVARCHAR(100) NULL,
    segmento             NVARCHAR(100) NULL,
    fecha_registro       NVARCHAR(50)  NULL,
    fecha_actualizacion  NVARCHAR(50)  NULL,
    LoteCargaId          INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    ArchivoOrigen        NVARCHAR(260) NOT NULL,
    FechaIngesta         DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

/* ===== STAGE (Silver): datos limpios y tipados ===== */
IF OBJECT_ID('stage.Cliente') IS NULL
CREATE TABLE stage.Cliente (
    id_cliente           INT           NOT NULL,
    nombre               NVARCHAR(200) NOT NULL,
    correo               NVARCHAR(200) NOT NULL,
    ciudad               NVARCHAR(100) NOT NULL,
    segmento             NVARCHAR(100) NOT NULL,
    fecha_registro       DATE          NOT NULL,
    fecha_actualizacion  DATE          NOT NULL,
    LoteCargaId          INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    CONSTRAINT PK_stage_Cliente PRIMARY KEY (LoteCargaId, id_cliente) -- 1 fila por cliente por lote
);
GO

/* ===== STAGE (Silver): registros rechazados con motivo ===== */
IF OBJECT_ID('stage.ClienteRechazado') IS NULL
CREATE TABLE stage.ClienteRechazado (
    RechazoId            INT IDENTITY(1,1) PRIMARY KEY,
    id_cliente           NVARCHAR(100) NULL,
    nombre               NVARCHAR(200) NULL,
    correo               NVARCHAR(200) NULL,
    ciudad               NVARCHAR(100) NULL,
    segmento             NVARCHAR(100) NULL,
    fecha_registro       NVARCHAR(50)  NULL,
    fecha_actualizacion  NVARCHAR(50)  NULL,
    LoteCargaId          INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    MotivoRechazo        NVARCHAR(400) NOT NULL,
    FechaRechazo         DATETIME2     NOT NULL DEFAULT SYSDATETIME()
);
GO

-- Verificación
SELECT s.name AS esquema, t.name AS tabla
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE s.name IN ('etl','bronze','stage')
ORDER BY s.name, t.name;
GO