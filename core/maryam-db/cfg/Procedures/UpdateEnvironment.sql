-- Changes the display name and sort order of one of the three fixed environments. Never adds or removes an
-- environment, and never changes its code.
CREATE PROCEDURE [cfg].[UpdateEnvironment]
    @EnvironmentCode VARCHAR (4),
    @EnvironmentName NVARCHAR (50),
    @SortOrder       TINYINT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);

    IF NOT EXISTS (SELECT 1 FROM [cfg].[Environment] WHERE [EnvironmentCode] = @EnvironmentCode)
    BEGIN
        SET @Message = N'Environment ''' + ISNULL(@EnvironmentCode, N'NULL') + N''' does not exist. Use DEV, QA or PROD.';
        THROW 51905, @Message, 1;
    END;

    IF @EnvironmentName IS NULL OR LEN(LTRIM(RTRIM(@EnvironmentName))) = 0
    BEGIN
        SET @Message = N'Environment name ''' + ISNULL(@EnvironmentName, N'') + N''' is not valid: it must not be blank.';
        THROW 51050, @Message, 1;
    END;

    IF @SortOrder IS NULL
    BEGIN
        SET @Message = N'Sort order ''NULL'' is not valid: use a number from 0 to 255.';
        THROW 51052, @Message, 1;
    END;

    BEGIN TRY
        UPDATE [cfg].[Environment]
        SET [EnvironmentName] = @EnvironmentName,
            [SortOrder] = @SortOrder
        WHERE [EnvironmentCode] = @EnvironmentCode;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() = 2627 AND ERROR_MESSAGE() LIKE N'%UQ_Environment_SortOrder%'
        BEGIN
            DECLARE @Owner VARCHAR (4) = (SELECT [EnvironmentCode] FROM [cfg].[Environment] WHERE [SortOrder] = @SortOrder);
            SET @Message = N'Sort order ' + CAST(@SortOrder AS NVARCHAR (10)) + N' is already used by environment ''' + @Owner + N'''.';
            THROW 51051, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
