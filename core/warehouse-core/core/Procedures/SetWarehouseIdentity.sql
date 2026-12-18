-- Records which client and environment this warehouse belongs to. It can be done once: a warehouse that already has
-- an identity rejects a second one, so its executions can never be attributed to another client or environment.
CREATE PROCEDURE [core].[SetWarehouseIdentity]
    @ClientCode      VARCHAR (30),
    @EnvironmentCode VARCHAR (4)
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF EXISTS (SELECT 1 FROM [core].[WarehouseIdentity])
    BEGIN
        SELECT @Message = N'This warehouse is already identified as client ''' + [ClientCode] + N''', environment ' + [EnvironmentCode]
            + N'. A warehouse can have only one identity.'
        FROM [core].[WarehouseIdentity];
        THROW 52001, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [core].[WarehouseIdentity] ([ClientCode], [EnvironmentCode]) VALUES (@ClientCode, @EnvironmentCode);
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_WarehouseIdentity_EnvironmentCode%'
        BEGIN
            SET @Message = N'Environment ''' + ISNULL(@EnvironmentCode, N'NULL') + N''' is unknown. Use DEV, QA or PROD.';
            THROW 52002, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_WarehouseIdentity_ClientCode_Format%'
        BEGIN
            SET @Message = N'Client code ''' + ISNULL(@ClientCode, N'NULL') + N''' is not valid: use only letters, digits and underscore, starting with a letter or underscore.';
            THROW 52003, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
