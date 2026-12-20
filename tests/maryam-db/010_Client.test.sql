EXEC tSQLt.NewTestClass 'ClientTests';
GO
CREATE PROCEDURE ClientTests.[test a new client is stored and can be found by its code]
AS
BEGIN
    DECLARE @ClientId INT;

    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme Corporation', @ClientId = @ClientId OUTPUT;

    DECLARE @Actual NVARCHAR (100) = (SELECT [DisplayName] FROM cfg.Client WHERE [ClientCode] = 'ACME' AND [ClientId] = @ClientId);
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme Corporation', @Actual = @Actual;
END;
GO
CREATE PROCEDURE ClientTests.[test a duplicate client code is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme Corporation';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%''ACME'' is already in use%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Another Acme';
END;
GO
CREATE PROCEDURE ClientTests.[test a client code differing only by case is a duplicate]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme Corporation';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%''acme'' is already in use%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddClient @ClientCode = 'acme', @DisplayName = N'Another Acme';
END;
GO
CREATE PROCEDURE ClientTests.[test an invalid client code is rejected with the allowed format]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%''Acme Corp'' is not valid: use only letters, digits and underscore%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddClient @ClientCode = 'Acme Corp', @DisplayName = N'Acme Corporation';
END;
GO
CREATE PROCEDURE ClientTests.[test client codes starting with a digit or holding accents or dashes are rejected]
AS
BEGIN
    DECLARE @Code VARCHAR (30), @Rejected INT = 0;
    DECLARE codes CURSOR LOCAL FAST_FORWARD FOR
        SELECT [Code] FROM (VALUES ('1ACME'), ('ACME-1'), ('Café'), ('ACME.1'), ('')) AS c ([Code]);
    OPEN codes;
    FETCH NEXT FROM codes INTO @Code;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        BEGIN TRY
            INSERT INTO cfg.Client ([ClientCode], [DisplayName]) VALUES (@Code, N'x');
        END TRY
        BEGIN CATCH
            SET @Rejected += 1;
        END CATCH;
        FETCH NEXT FROM codes INTO @Code;
    END;
    CLOSE codes;
    DEALLOCATE codes;

    EXEC tSQLt.AssertEquals @Expected = 5, @Actual = @Rejected;
END;
GO
CREATE PROCEDURE ClientTests.[test valid client codes are accepted]
AS
BEGIN
    INSERT INTO cfg.Client ([ClientCode], [DisplayName]) VALUES ('A', N'x'), ('_x1', N'x'), ('Acme_2', N'x');

    DECLARE @Actual INT = (SELECT COUNT(*) FROM cfg.Client);
    EXEC tSQLt.AssertEquals @Expected = 3, @Actual = @Actual;
END;
GO
CREATE PROCEDURE ClientTests.[test a blank display name is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Display name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'   ';
END;
GO
