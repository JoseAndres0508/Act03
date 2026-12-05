USE master;
GO

IF DB_ID('Act03_Medallion') IS NULL
    CREATE DATABASE Act03_Medallion;
GO

USE Act03_Medallion;
GO

IF SCHEMA_ID('etl')    IS NULL EXEC('CREATE SCHEMA etl');
IF SCHEMA_ID('bronze') IS NULL EXEC('CREATE SCHEMA bronze');
IF SCHEMA_ID('stage')  IS NULL EXEC('CREATE SCHEMA stage');
IF SCHEMA_ID('gold')   IS NULL EXEC('CREATE SCHEMA gold');
GO

SELECT name AS esquema FROM sys.schemas
WHERE name IN ('etl','bronze','stage','gold');
GO