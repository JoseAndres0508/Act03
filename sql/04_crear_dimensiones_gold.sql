/* =====================================================================
   04_crear_dimensiones_gold.sql        (Gold: esquema gold)

   SECCION A - Responsable: Sebastian Salazar Diaz
     gold.DimCliente      (SCD0 fecha_registro, SCD1 nombre/correo, SCD3 ciudad)
     gold.DimClienteSCD2  (SCD2 segmento)
     gold.AlertaSCD0      (cambios de fecha_registro detectados y NO aplicados)

   SECCION B - Responsable: Kendall Rodriguez Saenz (al final del archivo)

   Re-ejecutable: cada objeto se crea solo si no existe.
   ===================================================================== */
USE Act03_Medallion;
GO

-- Requerido por el indice filtrado (sqlcmd lo trae en OFF, SSMS en ON)
SET QUOTED_IDENTIFIER ON;
GO

/* ===================== SECCION A (Salazar) ===================== */

/* Dimension actual: una fila por cliente.
   ciudad_actual / ciudad_anterior las mantiene el script 06 (SCD3). */
IF OBJECT_ID('gold.DimCliente') IS NULL
CREATE TABLE gold.DimCliente (
    id_cliente                INT           NOT NULL,
    nombre                    NVARCHAR(200) NOT NULL,   -- SCD1
    correo                    NVARCHAR(200) NOT NULL,   -- SCD1
    fecha_registro            DATE          NOT NULL,   -- SCD0
    ciudad_actual             NVARCHAR(100) NOT NULL,   -- SCD3
    ciudad_anterior           NVARCHAR(100) NULL,       -- SCD3
    FechaUltimaActualizacion  DATE          NOT NULL,
    LoteCargaId               INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    CONSTRAINT PK_gold_DimCliente PRIMARY KEY (id_cliente)
);
GO

/* Versiones de segmento (SCD2): varias filas por cliente, una sola vigente.
   FechaFin de la version vigente = 9999-12-31; consulta puntual:
   FechaInicio <= fecha AND fecha < FechaFin */
IF OBJECT_ID('gold.DimClienteSCD2') IS NULL
CREATE TABLE gold.DimClienteSCD2 (
    ClienteSK    INT IDENTITY(1,1) NOT NULL,
    id_cliente   INT           NOT NULL,
    segmento     NVARCHAR(100) NOT NULL,
    FechaInicio  DATE          NOT NULL,
    FechaFin     DATE          NOT NULL CONSTRAINT DF_DimClienteSCD2_FechaFin DEFAULT ('9999-12-31'),
    EsActual     BIT           NOT NULL CONSTRAINT DF_DimClienteSCD2_EsActual DEFAULT (1),
    LoteCargaId  INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    CONSTRAINT PK_gold_DimClienteSCD2 PRIMARY KEY (ClienteSK)
);
GO

-- Maximo una version vigente por cliente
IF NOT EXISTS (SELECT 1 FROM sys.indexes
               WHERE name = 'UX_DimClienteSCD2_Actual' AND object_id = OBJECT_ID('gold.DimClienteSCD2'))
    CREATE UNIQUE INDEX UX_DimClienteSCD2_Actual
        ON gold.DimClienteSCD2 (id_cliente) WHERE EsActual = 1;
GO

/* Alertas SCD0: fecha_registro recibida distinta a la guardada (no se modifica Gold) */
IF OBJECT_ID('gold.AlertaSCD0') IS NULL
CREATE TABLE gold.AlertaSCD0 (
    AlertaId       INT IDENTITY(1,1) NOT NULL,
    id_cliente     INT           NOT NULL,
    ValorGuardado  DATE          NOT NULL,
    ValorRecibido  DATE          NOT NULL,
    LoteCargaId    INT           NOT NULL REFERENCES etl.LoteCarga(LoteCargaId),
    Fecha          DATETIME2     NOT NULL CONSTRAINT DF_AlertaSCD0_Fecha DEFAULT (SYSDATETIME()),
    CONSTRAINT PK_gold_AlertaSCD0 PRIMARY KEY (AlertaId)
);
GO

/* ===================== SECCION B (Kendall) ===================== */
-- gold.HistClienteSCD4
-- gold.DimClienteSCD6
GO

-- Verificacion
SELECT s.name AS esquema, t.name AS tabla
FROM sys.tables t JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE s.name = 'gold'
ORDER BY t.name;
GO
