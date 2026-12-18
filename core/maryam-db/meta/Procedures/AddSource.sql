-- Adds a source to a client. The connection is given by name and must belong to the same client.
CREATE PROCEDURE [meta].[AddSource]
    @ClientCode     VARCHAR (30),
    @SourceName     NVARCHAR (100),
    @SourceType     VARCHAR (20),
    @ConnectionName NVARCHAR (100),
    @SourceId       INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @ClientId INT = (SELECT [ClientId] FROM [cfg].[Client] WHERE [ClientCode] = @ClientCode);

    IF @ClientId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' does not exist.';
        THROW 51040, @Message, 1;
    END;

    DECLARE @ConnectionId INT = (SELECT [ConnectionId] FROM [cfg].[Connection] WHERE [ClientId] = @ClientId AND [ConnectionName] = @ConnectionName);
    IF @ConnectionId IS NULL
    BEGIN
        SET @Message = N'Client ''' + @ClientCode + N''' has no connection named ''' + @ConnectionName + N'''.';
        THROW 51041, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [meta].[Source] ([ClientId], [SourceName], [SourceType], [ConnectionId])
        VALUES (@ClientId, @SourceName, @SourceType, @ConnectionId);

        SET @SourceId = SCOPE_IDENTITY();
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_Source_SourceType%'
        BEGIN
            SET @Message = N'Source type ''' + ISNULL(@SourceType, N'NULL') + N''' is not supported. Use SQL Server, PostgreSQL, MongoDB, Azure or Salesforce.';
            THROW 51042, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_Source_Client_SourceName%'
        BEGIN
            SET @Message = N'Client ''' + @ClientCode + N''' already has a source named ''' + @SourceName + N'''.';
            THROW 51043, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
