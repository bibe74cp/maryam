EXEC tSQLt.NewTestClass 'Harness';
GO
CREATE PROCEDURE Harness.[test the harness runs a test]
AS
BEGIN
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = 1;
END;
GO
