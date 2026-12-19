/* KBO Logistics Insights: database, schemas, staging (stg) and the local copy of KBO (ods). Safe to run again. */
IF DB_ID('KboLogistics') IS NULL CREATE DATABASE KboLogistics;
GO
ALTER DATABASE KboLogistics SET RECOVERY SIMPLE;
GO
USE KboLogistics;
GO
IF SCHEMA_ID('stg') IS NULL EXEC('CREATE SCHEMA stg');
IF SCHEMA_ID('ods') IS NULL EXEC('CREATE SCHEMA ods');
IF SCHEMA_ID('dw')  IS NULL EXEC('CREATE SCHEMA dw');
IF SCHEMA_ID('etl') IS NULL EXEC('CREATE SCHEMA etl');
IF SCHEMA_ID('rpt') IS NULL EXEC('CREATE SCHEMA rpt');
GO
DROP TABLE IF EXISTS stg.Meta, stg.Code, stg.Enterprise, stg.Establishment, stg.Address, stg.Denomination, stg.Activity, stg.DeletedKey;
-- Staging takes the CSV as text: one bad date may never stop a load of millions of rows. Typing happens in T-SQL.
CREATE TABLE stg.Meta         (Variable nvarchar(50), Value nvarchar(50));
CREATE TABLE stg.Code         (Category nvarchar(50), Code nvarchar(20), Language nvarchar(5), Description nvarchar(500));
CREATE TABLE stg.Enterprise   (EnterpriseNumber nvarchar(20), Status nvarchar(5), JuridicalSituation nvarchar(5), TypeOfEnterprise nvarchar(5), JuridicalForm nvarchar(5), JuridicalFormCAC nvarchar(5), StartDate nvarchar(20));
CREATE TABLE stg.Establishment(EstablishmentNumber nvarchar(20), StartDate nvarchar(20), EnterpriseNumber nvarchar(20));
CREATE TABLE stg.Address      (EntityNumber nvarchar(20), TypeOfAddress nvarchar(10), CountryNL nvarchar(100), Zipcode nvarchar(20), MunicipalityNL nvarchar(200), StreetNL nvarchar(200), HouseNumber nvarchar(50), Box nvarchar(50));
CREATE TABLE stg.Denomination (EntityNumber nvarchar(20), Language nvarchar(5), TypeOfDenomination nvarchar(5), Denomination nvarchar(400));
CREATE TABLE stg.Activity     (EntityNumber nvarchar(20), ActivityGroup nvarchar(5), NaceVersion nvarchar(5), NaceCode nvarchar(10), Classification nvarchar(10));
CREATE TABLE stg.DeletedKey   (SourceTable nvarchar(30) NOT NULL, EntityNumber nvarchar(20) NOT NULL);
GO
DROP TABLE IF EXISTS ods.Enterprise, ods.Establishment, ods.Address, ods.Denomination, ods.Activity, ods.Code;
CREATE TABLE ods.Code         (Category varchar(30) NOT NULL, Code varchar(10) NOT NULL, Language char(2) NOT NULL, Description nvarchar(500) NOT NULL, CONSTRAINT PK_Code PRIMARY KEY (Category, Code, Language));
CREATE TABLE ods.Enterprise   (EnterpriseNumber char(12) NOT NULL CONSTRAINT PK_Enterprise PRIMARY KEY, TypeOfEnterprise char(1) NOT NULL, JuridicalForm char(3) NULL, JuridicalSituation char(3) NULL, StartDate date NULL);
CREATE TABLE ods.Establishment(EstablishmentNumber char(13) NOT NULL CONSTRAINT PK_Establishment PRIMARY KEY, EnterpriseNumber char(12) NOT NULL, StartDate date NULL);
CREATE TABLE ods.Address      (EntityNumber varchar(13) NOT NULL, TypeOfAddress char(4) NOT NULL, IsForeign bit NOT NULL, Zipcode varchar(10) NULL, Municipality nvarchar(200) NULL, Street nvarchar(200) NULL, HouseNumber nvarchar(50) NULL, Box nvarchar(50) NULL);
CREATE TABLE ods.Denomination (EntityNumber varchar(13) NOT NULL, Language char(1) NOT NULL, TypeOfDenomination char(3) NOT NULL, Denomination nvarchar(400) NOT NULL);
CREATE TABLE ods.Activity     (EntityNumber varchar(13) NOT NULL, ActivityGroup char(3) NOT NULL, NaceCode varchar(5) NOT NULL, Classification char(4) NOT NULL);
CREATE CLUSTERED INDEX CX_Address      ON ods.Address (EntityNumber, TypeOfAddress);
CREATE CLUSTERED INDEX CX_Denomination ON ods.Denomination (EntityNumber, TypeOfDenomination, Language);
CREATE CLUSTERED INDEX CX_Activity     ON ods.Activity (EntityNumber, Classification, ActivityGroup);
CREATE INDEX IX_Establishment_Enterprise ON ods.Establishment (EnterpriseNumber);
GO
DROP TABLE IF EXISTS etl.DataQualityResult, etl.RejectedRow, etl.LoadLog;
CREATE TABLE etl.LoadLog (
    LoadId int IDENTITY PRIMARY KEY, ExtractNumber int NOT NULL, ExtractType varchar(10) NOT NULL, SnapshotDate date NOT NULL,
    StartedAt datetime2(0) NOT NULL DEFAULT sysdatetime(), FinishedAt datetime2(0) NULL, Status varchar(10) NOT NULL DEFAULT 'Running',
    RowsStaged int NULL, CompaniesNew int NULL, CompaniesChanged int NULL, CompaniesStopped int NULL, Message nvarchar(2000) NULL);
CREATE UNIQUE INDEX UX_LoadLog_Done ON etl.LoadLog (ExtractNumber, ExtractType) WHERE Status = 'Done'; -- one file can never be loaded twice
CREATE TABLE etl.RejectedRow (RejectedAt datetime2(0) NOT NULL DEFAULT sysdatetime(), SourceFile nvarchar(260) NULL, ErrorCode int NULL, ErrorColumn int NULL, RawRow nvarchar(4000) NULL);
CREATE TABLE etl.DataQualityResult (LoadId int NOT NULL REFERENCES etl.LoadLog, CheckName varchar(60) NOT NULL, Severity varchar(10) NOT NULL, RowsFailed int NOT NULL, RowsChecked int NOT NULL, PRIMARY KEY (LoadId, CheckName));
GO
