-- Changes a column of a source table. A parameter left NULL keeps the current value.
CREATE PROCEDURE [meta].[UpdateSourceColumn]
    @ClientCode      VARCHAR (30),
    @SourceName      NVARCHAR (100),
    @SchemaName      NVARCHAR (128),
    @TableName       NVARCHAR (128),
    @ColumnName      NVARCHAR (128),
    @DataType        NVARCHAR (128) = NULL,
    @IsNullable      BIT = NULL,
    @OrdinalPosition INT = NULL,
    @IsKey           BIT = NULL,
    @IsSynchronized  BIT = NULL
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @Message NVARCHAR (2048);
    DECLARE @TableFullName NVARCHAR (300) = @SchemaName + N'.' + @TableName;
    DECLARE @SourceColumnId INT =
        (SELECT col.[SourceColumnId]
         FROM [meta].[SourceColumn] AS col
         INNER JOIN [meta].[SourceTable] AS t ON t.[SourceTableId] = col.[SourceTableId]
         INNER JOIN [meta].[Source] AS s ON s.[SourceId] = t.[SourceId]
         INNER JOIN [cfg].[Client] AS c ON c.[ClientId] = s.[ClientId]
         WHERE c.[ClientCode] = @ClientCode AND s.[SourceName] = @SourceName AND t.[SchemaName] = @SchemaName
           AND t.[TableName] = @TableName AND col.[ColumnName] = @ColumnName);

    IF @SourceColumnId IS NULL
    BEGIN
        SET @Message = N'Table ' + @TableFullName + N' of source ''' + @SourceName + N''' of client ''' + @ClientCode
            + N''' has no column named ''' + @ColumnName + N'''.';
        THROW 51065, @Message, 1;
    END;

    BEGIN TRY
        UPDATE [meta].[SourceColumn]
        SET [DataType] = ISNULL(@DataType, [DataType]),
            [IsNullable] = ISNULL(@IsNullable, [IsNullable]),
            [OrdinalPosition] = ISNULL(@OrdinalPosition, [OrdinalPosition]),
            [IsKey] = ISNULL(@IsKey, [IsKey]),
            [IsSynchronized] = ISNULL(@IsSynchronized, [IsSynchronized])
        WHERE [SourceColumnId] = @SourceColumnId;
    END TRY
    BEGIN CATCH
        DECLARE @Error NVARCHAR (2048) = ERROR_MESSAGE();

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
