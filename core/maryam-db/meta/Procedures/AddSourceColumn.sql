-- Adds a column to a source table.
CREATE PROCEDURE [meta].[AddSourceColumn]
    @ClientCode      VARCHAR (30),
    @SourceName      NVARCHAR (100),
    @SchemaName      NVARCHAR (128),
    @TableName       NVARCHAR (128),
    @ColumnName      NVARCHAR (128),
    @DataType        NVARCHAR (128),
    @IsNullable      BIT,
    @OrdinalPosition INT,
    @IsKey           BIT = 0,
    @IsSynchronized  BIT = 0,
    @SourceColumnId  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @SourceTableId INT =
        (SELECT t.[SourceTableId]
         FROM [meta].[SourceTable] AS t
         INNER JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId]
         INNER JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId]
         WHERE c.[ClientCode] = @ClientCode AND s.[SourceName] = @SourceName AND t.[SchemaName] = @SchemaName AND t.[TableName] = @TableName);

    IF @SourceTableId IS NULL
    BEGIN
        SET @Message = N'Source ''' + @SourceName + N''' of client ''' + @ClientCode + N''' has no table ' + @SchemaName + N'.' + @TableName + N'.';
        THROW 51060, @Message, 1;
    END;

    BEGIN TRY
        INSERT INTO [meta].[SourceColumn] ([SourceTableId], [ColumnName], [DataType], [IsNullable], [OrdinalPosition], [IsKey], [IsSynchronized])
        VALUES (@SourceTableId, @ColumnName, @DataType, @IsNullable, @OrdinalPosition, ISNULL(@IsKey, 0), ISNULL(@IsSynchronized, 0));

        SET @SourceColumnId = SCOPE_IDENTITY();
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();
        DECLARE @TableFullName NVARCHAR (300) = @SchemaName + N'.' + @TableName;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_SourceColumn_Table_ColumnName%'
        BEGIN
            SET @Message = N'Table ' + @TableFullName + N' already has a column named ''' + @ColumnName + N'''.';
            THROW 51061, @Message, 1;
        END;

        IF ERROR_NUMBER() = 2627 AND @Error LIKE N'%UQ_SourceColumn_Table_OrdinalPosition%'
        BEGIN
            SET @Message = N'Table ' + @TableFullName + N' already has a column at position ' + CONVERT(NVARCHAR (11), @OrdinalPosition) + N'.';
            THROW 51062, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_SourceColumn_Key_NotNullable%'
        BEGIN
            SET @Message = N'Column ''' + @ColumnName + N''' of table ' + @TableFullName + N' is part of the key and cannot be nullable.';
            THROW 51063, @Message, 1;
        END;

        IF ERROR_NUMBER() = 547 AND @Error LIKE N'%CK_SourceColumn_OrdinalPosition%'
        BEGIN
            SET @Message = N'Position ' + CONVERT(NVARCHAR (11), @OrdinalPosition) + N' of column ''' + @ColumnName + N''' is not valid: it must be 1 or more.';
            THROW 51064, @Message, 1;
        END;

        THROW;
    END CATCH;
END;
