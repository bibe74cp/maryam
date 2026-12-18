EXEC tSQLt.NewTestClass 'IdentityTests';
GO
CREATE PROCEDURE IdentityTests.[test the identity of a warehouse is recorded once]
AS
BEGIN
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';

    DECLARE @Actual NVARCHAR (100) = (SELECT CONCAT([ClientCode], N'/', [EnvironmentCode]) FROM core.WarehouseIdentity);
    EXEC tSQLt.AssertEqualsString @Expected = N'ACME/QA', @Actual = @Actual;
END;
GO
CREATE PROCEDURE IdentityTests.[test a second identity is rejected through the procedure and the first one is named]
AS
BEGIN
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'QA';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%already identified as client ''ACME'', environment QA%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC core.SetWarehouseIdentity @ClientCode = 'GLOBEX', @EnvironmentCode = 'PROD';
END;
GO
CREATE PROCEDURE IdentityTests.[test a second row is rejected when inserted directly]
AS
BEGIN
    INSERT INTO core.WarehouseIdentity ([ClientCode], [EnvironmentCode]) VALUES ('ACME', 'QA');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%PK_WarehouseIdentity%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO core.WarehouseIdentity ([ClientCode], [EnvironmentCode]) VALUES ('GLOBEX', 'PROD');
END;
GO
CREATE PROCEDURE IdentityTests.[test a row with another identity number is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_WarehouseIdentity_SingleRow%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO core.WarehouseIdentity ([IdentityId], [ClientCode], [EnvironmentCode]) VALUES (2, 'ACME', 'QA');
END;
GO
CREATE PROCEDURE IdentityTests.[test an unknown environment is rejected and named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment ''UAT'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'UAT';
END;
GO
CREATE PROCEDURE IdentityTests.[test an unknown environment is rejected when inserted directly]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%CK_WarehouseIdentity_EnvironmentCode%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    INSERT INTO core.WarehouseIdentity ([ClientCode], [EnvironmentCode]) VALUES ('ACME', 'dev ');
END;
GO
CREATE PROCEDURE IdentityTests.[test an invalid client code is rejected and named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client code ''Acme Corp'' is not valid%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC core.SetWarehouseIdentity @ClientCode = 'Acme Corp', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE IdentityTests.[test a rejected identity leaves the warehouse without one]
AS
BEGIN
    BEGIN TRY EXEC core.SetWarehouseIdentity @ClientCode = 'ACME', @EnvironmentCode = 'UAT'; END TRY
    BEGIN CATCH END CATCH;

    DECLARE @Count INT = (SELECT COUNT(*) FROM core.WarehouseIdentity);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Count;
END;
GO
