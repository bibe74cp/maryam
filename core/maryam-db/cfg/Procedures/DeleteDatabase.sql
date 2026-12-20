-- Removes a recorded client database. Nothing references a client database, so it can always be removed.
CREATE PROCEDURE [cfg].[DeleteDatabase]
    @DatabaseId INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM [cfg].[ClientDatabase] WHERE [DatabaseId] = @DatabaseId)
    BEGIN
        DECLARE @Message NVARCHAR (2048) = N'Database ''' + ISNULL(CAST(@DatabaseId AS NVARCHAR (20)), N'NULL') + N''' does not exist.';
        THROW 51903, @Message, 1;
    END;

    DELETE FROM [cfg].[ClientDatabase] WHERE [DatabaseId] = @DatabaseId;
END;
