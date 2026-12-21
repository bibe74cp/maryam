EXEC tSQLt.NewTestClass 'ChangeTests';
GO
CREATE PROCEDURE ChangeTests.[test changing a client stores the new code and display name and keeps its identifier]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC cfg.UpdateClient @ClientId = @ClientId, @ClientCode = 'ACME_NEW', @DisplayName = N'Acme Corporation';

    DECLARE @Code VARCHAR (30), @Name NVARCHAR (100);
    SELECT @Code = [ClientCode], @Name = [DisplayName] FROM cfg.Client WHERE [ClientId] = @ClientId;
    EXEC tSQLt.AssertEqualsString @Expected = 'ACME_NEW', @Actual = @Code;
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme Corporation', @Actual = @Name;

    DECLARE @Rows INT = (SELECT COUNT(*) FROM cfg.Client);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Rows;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a client to a code already in use is rejected and the code is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'GLOBEX');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client code ''ACME'' is already in use%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateClient @ClientId = @ClientId, @ClientCode = 'ACME', @DisplayName = N'Globex';

    DECLARE @Code VARCHAR (30) = (SELECT [ClientCode] FROM cfg.Client WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEqualsString @Expected = 'GLOBEX', @Actual = @Code;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a client to an invalid code is rejected and the code is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client code ''Acme Corp'' is not valid: use only letters, digits and underscore%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateClient @ClientId = @ClientId, @ClientCode = 'Acme Corp', @DisplayName = N'Acme';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a client to a blank display name is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Display name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateClient @ClientId = @ClientId, @ClientCode = 'ACME', @DisplayName = N'   ';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a missing client is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.UpdateClient @ClientId = 999999, @ClientCode = 'ACME', @DisplayName = N'Acme';
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51901, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE ChangeTests.[test renaming a server moves the connections of its client to the new name]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'acme-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC cfg.UpdateServer @ClientId = @ClientId, @ServerName = N'acme-sql02';

    DECLARE @Server NVARCHAR (256) = (SELECT [ServerName] FROM cfg.Server WHERE [ClientId] = @ClientId);
    DECLARE @ConnectionServer NVARCHAR (256) = (SELECT [ServerName] FROM cfg.Connection WHERE [ClientId] = @ClientId AND [ConnectionName] = N'CRM');
    EXEC tSQLt.AssertEqualsString @Expected = N'acme-sql02', @Actual = @Server;
    EXEC tSQLt.AssertEqualsString @Expected = N'acme-sql02', @Actual = @ConnectionServer;
END;
GO
CREATE PROCEDURE ChangeTests.[test renaming a server to a name used by another client is rejected naming both clients and changes nothing]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddClient @ClientCode = 'GLOBEX', @DisplayName = N'Globex';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddServer @ClientCode = 'GLOBEX', @ServerName = N'globex-sql01';
    EXEC cfg.AddConnection @ClientCode = 'GLOBEX', @ConnectionName = N'ERP', @ServerName = N'globex-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'GLOBEX');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Server ''ACME-SQL01'' is already recorded for client ''ACME'' and cannot also be recorded for client ''GLOBEX''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateServer @ClientId = @ClientId, @ServerName = N'ACME-SQL01';

    DECLARE @Server NVARCHAR (256) = (SELECT [ServerName] FROM cfg.Server WHERE [ClientId] = @ClientId);
    DECLARE @ConnectionServer NVARCHAR (256) = (SELECT [ServerName] FROM cfg.Connection WHERE [ClientId] = @ClientId AND [ConnectionName] = N'ERP');
    EXEC tSQLt.AssertEqualsString @Expected = N'globex-sql01', @Actual = @Server;
    EXEC tSQLt.AssertEqualsString @Expected = N'globex-sql01', @Actual = @ConnectionServer;
END;
GO
CREATE PROCEDURE ChangeTests.[test renaming a server to a blank name is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Server name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateServer @ClientId = @ClientId, @ServerName = N'   ';
END;
GO
CREATE PROCEDURE ChangeTests.[test renaming a missing server is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.UpdateServer @ClientId = 999999, @ServerName = N'sql01';
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51902, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database stores the new name, role and environment]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    -- The environment code is taken in its canonical spelling, whatever the letter case given.
    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'qa';

    DECLARE @Name NVARCHAR (128), @Role VARCHAR (15), @Environment VARCHAR (4);
    SELECT @Name = [DatabaseName], @Role = [DatabaseRole], @Environment = [EnvironmentCode] FROM cfg.ClientDatabase WHERE [DatabaseId] = @DatabaseId;
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme_DWH_QA', @Actual = @Name;
    EXEC tSQLt.AssertEqualsString @Expected = 'WAREHOUSE', @Actual = @Role;
    EXEC tSQLt.AssertEqualsString @Expected = 'QA', @Actual = @Environment;

    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING', @EnvironmentCode = NULL;

    SELECT @Name = [DatabaseName], @Role = [DatabaseRole], @Environment = [EnvironmentCode] FROM cfg.ClientDatabase WHERE [DatabaseId] = @DatabaseId;
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme_Landing', @Actual = @Name;
    EXEC tSQLt.AssertEqualsString @Expected = 'COMMON_LANDING', @Actual = @Role;
    DECLARE @HasEnvironment BIT = CASE WHEN @Environment IS NULL THEN 0 ELSE 1 END;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @HasEnvironment;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to an environment already taken is rejected and the environment is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DevId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DevId OUTPUT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment QA of client ''ACME'' already has the warehouse database ''Acme_DWH_QA''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DevId, @DatabaseName = N'Acme_DWH_DEV2', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';

    DECLARE @Environment VARCHAR (4) = (SELECT [EnvironmentCode] FROM cfg.ClientDatabase WHERE [DatabaseId] = @DevId);
    EXEC tSQLt.AssertEqualsString @Expected = 'DEV', @Actual = @Environment;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to a name already recorded for the client is rejected and both roles are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DevId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DevId OUTPUT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'QA';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Database ''Acme_DWH_QA'' on server ''acme-sql01'' is already recorded as the warehouse of environment QA of client ''ACME'' and cannot also be recorded as the warehouse of environment DEV%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DevId, @DatabaseName = N'Acme_DWH_QA', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';

    DECLARE @Name NVARCHAR (128) = (SELECT [DatabaseName] FROM cfg.ClientDatabase WHERE [DatabaseId] = @DevId);
    EXEC tSQLt.AssertEqualsString @Expected = N'Acme_DWH_DEV', @Actual = @Name;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to a blank name or unknown role is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Database name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'   ', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to an unknown role is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Database role ''STAGING'' is unknown. Use WAREHOUSE or COMMON_LANDING%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'STAGING', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to an unknown environment is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment ''UAT'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'UAT';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a database to the common Landing cannot give it an environment]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%shared by all environments and cannot be given an environment%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateDatabase @DatabaseId = @DatabaseId, @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING', @EnvironmentCode = 'DEV';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a missing database is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.UpdateDatabase @DatabaseId = 999999, @DatabaseName = N'DWH', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51903, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a connection stores the new server, database, method and reference]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM2', @ServerName = N'crm-sql02',
        @DatabaseName = N'CRM_DB', @AuthenticationMethod = 'Secret', @CredentialRef = N'keyvault://acme-kv/crm-login', @LoginName = N'crm_reader';

    DECLARE @Name NVARCHAR (100), @Server NVARCHAR (256), @Database NVARCHAR (128), @Method VARCHAR (20), @Reference NVARCHAR (400);
    SELECT @Name = [ConnectionName], @Server = [ServerName], @Database = [DatabaseName], @Method = [AuthenticationMethod], @Reference = [CredentialRef]
    FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    EXEC tSQLt.AssertEqualsString @Expected = N'CRM2', @Actual = @Name;
    EXEC tSQLt.AssertEqualsString @Expected = N'crm-sql02', @Actual = @Server;
    EXEC tSQLt.AssertEqualsString @Expected = N'CRM_DB', @Actual = @Database;
    EXEC tSQLt.AssertEqualsString @Expected = 'Secret', @Actual = @Method;
    EXEC tSQLt.AssertEqualsString @Expected = N'keyvault://acme-kv/crm-login', @Actual = @Reference;
END;
GO
CREATE PROCEDURE ChangeTests.[test a connection changed to the secret method needs a reference]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%needs a credential reference when its authentication method is Secret%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Secret', @CredentialRef = NULL, @LoginName = N'crm_reader';

    DECLARE @Method VARCHAR (20) = (SELECT [AuthenticationMethod] FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId);
    EXEC tSQLt.AssertEqualsString @Expected = 'Integrated', @Actual = @Method;
END;
GO
CREATE PROCEDURE ChangeTests.[test a connection changed to a secret value in place of a reference is rejected without echoing it]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    DECLARE @Message NVARCHAR (2048) = N'';
    BEGIN TRY
        EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N'crm-sql01',
            @AuthenticationMethod = 'Secret', @CredentialRef = N'P@ssw0rd!', @LoginName = N'crm_reader';
    END TRY
    BEGIN CATCH
        SET @Message = ERROR_MESSAGE();
    END CATCH;

    IF @Message NOT LIKE N'%must be a reference such as keyvault://vault/secret, not a secret value%'
        EXEC tSQLt.Fail 'Expected the credential reference to be rejected, got: ', @Message;
    IF @Message LIKE N'%P@ssw0rd%'
        EXEC tSQLt.Fail 'The rejected secret must not be echoed in the error.';

    DECLARE @Method VARCHAR (20), @Reference NVARCHAR (400);
    SELECT @Method = [AuthenticationMethod], @Reference = [CredentialRef] FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId;
    EXEC tSQLt.AssertEqualsString @Expected = 'Integrated', @Actual = @Method;
    DECLARE @HasReference BIT = CASE WHEN @Reference IS NULL THEN 0 ELSE 1 END;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @HasReference;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a connection to an unknown authentication method is rejected and named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Authentication method ''Magic'' is unknown%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Magic';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a connection to a name used by another connection of the client is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ErpId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'ERP', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ErpId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' already has a connection named ''CRM''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateConnection @ConnectionId = @ErpId, @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';

    DECLARE @Name NVARCHAR (100) = (SELECT [ConnectionName] FROM cfg.Connection WHERE [ConnectionId] = @ErpId);
    EXEC tSQLt.AssertEqualsString @Expected = N'ERP', @Actual = @Name;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a connection to a blank name or blank server is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'   ', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a connection to a blank server is rejected]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Server name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateConnection @ConnectionId = @ConnectionId, @ConnectionName = N'CRM', @ServerName = N'   ', @AuthenticationMethod = 'Integrated';
END;
GO
CREATE PROCEDURE ChangeTests.[test changing a missing connection is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.UpdateConnection @ConnectionId = 999999, @ConnectionName = N'CRM', @ServerName = N'sql01', @AuthenticationMethod = 'Integrated';
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51904, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing the display name and sort order of an environment keeps the fixed codes]
AS
BEGIN
    EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'Quality assurance team', @SortOrder = 0;

    DECLARE @Name NVARCHAR (50), @SortOrder TINYINT;
    SELECT @Name = [EnvironmentName], @SortOrder = [SortOrder] FROM cfg.Environment WHERE [EnvironmentCode] = 'QA';
    EXEC tSQLt.AssertEqualsString @Expected = N'Quality assurance team', @Actual = @Name;
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @SortOrder;

    DECLARE @Codes NVARCHAR (100) = (SELECT STRING_AGG([EnvironmentCode], ',') WITHIN GROUP (ORDER BY [EnvironmentCode]) FROM cfg.Environment);
    EXEC tSQLt.AssertEqualsString @Expected = N'DEV,PROD,QA', @Actual = @Codes;

    DECLARE @Order NVARCHAR (100) = (SELECT STRING_AGG([EnvironmentCode], ',') WITHIN GROUP (ORDER BY [SortOrder]) FROM cfg.Environment);
    EXEC tSQLt.AssertEqualsString @Expected = N'QA,DEV,PROD', @Actual = @Order;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing an environment to a sort order already taken is rejected and the sort order is named]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Sort order 1 is already used by environment ''DEV''%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'Quality assurance', @SortOrder = 1;

    DECLARE @SortOrder TINYINT = (SELECT [SortOrder] FROM cfg.Environment WHERE [EnvironmentCode] = 'QA');
    EXEC tSQLt.AssertEquals @Expected = 2, @Actual = @SortOrder;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing an environment to a blank name or no sort order is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Environment name ''   '' is not valid: it must not be blank%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'   ', @SortOrder = 2;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing an environment without a sort order is rejected]
AS
BEGIN
    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Sort order ''NULL'' is not valid%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.UpdateEnvironment @EnvironmentCode = 'QA', @EnvironmentName = N'Quality assurance', @SortOrder = NULL;
END;
GO
CREATE PROCEDURE ChangeTests.[test changing an unknown environment is rejected and named as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.UpdateEnvironment @EnvironmentCode = 'UAT', @EnvironmentName = N'User acceptance', @SortOrder = 4;
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51905, @Actual = @Number;
    IF @Message NOT LIKE N'%Environment ''UAT'' does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
EXEC tSQLt.NewTestClass 'DeleteTests';
GO
CREATE PROCEDURE DeleteTests.[test a client with nothing recorded is removed]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC cfg.DeleteClient @ClientId = @ClientId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Client WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test a client with a server is not removed and the server is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Client ''ACME'' still has the server ''acme-sql01'' recorded. Remove them before removing the client.%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.DeleteClient @ClientId = @ClientId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Client WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test a client with server, databases, connections and sources is not removed and each is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_Landing', @DatabaseRole = 'COMMON_LANDING';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'acme-sql01', @AuthenticationMethod = 'Integrated';
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM Source', @SourceType = 'SQL Server', @ConnectionName = N'CRM';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%still has the server ''acme-sql01'', databases ''Acme_Landing'', connections ''CRM'', sources ''CRM Source'' recorded%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.DeleteClient @ClientId = @ClientId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Client WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test removing a missing client is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.DeleteClient @ClientId = 999999;
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51901, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE DeleteTests.[test a server with databases is not removed and the databases are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Server ''acme-sql01'' of client ''ACME'' still has databases ''Acme_DWH_DEV'' recorded. Remove them before removing the server.%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.DeleteServer @ClientId = @ClientId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Server WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test a server with connections is not removed and the connections are named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'acme-sql01', @AuthenticationMethod = 'Integrated';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Server ''acme-sql01'' of client ''ACME'' still has connections ''CRM'' recorded%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.DeleteServer @ClientId = @ClientId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Server WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test a server with no databases or connections is removed and the client stays]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    EXEC cfg.DeleteServer @ClientId = @ClientId;

    DECLARE @Servers INT = (SELECT COUNT(*) FROM cfg.Server WHERE [ClientId] = @ClientId);
    DECLARE @Clients INT = (SELECT COUNT(*) FROM cfg.Client WHERE [ClientId] = @ClientId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Servers;
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Clients;
END;
GO
CREATE PROCEDURE DeleteTests.[test removing the server of a client that has none is rejected as not found]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ClientId INT = (SELECT [ClientId] FROM cfg.Client WHERE [ClientCode] = 'ACME');

    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.DeleteServer @ClientId = @ClientId;
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51902, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE DeleteTests.[test a client database is removed]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    EXEC cfg.AddServer @ClientCode = 'ACME', @ServerName = N'acme-sql01';
    DECLARE @DatabaseId INT;
    EXEC cfg.AddDatabase @ClientCode = 'ACME', @DatabaseName = N'Acme_DWH_DEV', @DatabaseRole = 'WAREHOUSE', @EnvironmentCode = 'DEV', @DatabaseId = @DatabaseId OUTPUT;

    EXEC cfg.DeleteDatabase @DatabaseId = @DatabaseId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.ClientDatabase WHERE [DatabaseId] = @DatabaseId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test removing a missing database is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.DeleteDatabase @DatabaseId = 999999;
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51903, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO
CREATE PROCEDURE DeleteTests.[test a connection used by a source is not removed and the source is named]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;
    EXEC meta.AddSource @ClientCode = 'ACME', @SourceName = N'CRM Source', @SourceType = 'SQL Server', @ConnectionName = N'CRM';

    EXEC tSQLt.ExpectException @ExpectedMessagePattern = N'%Connection ''CRM'' of client ''ACME'' is still used by sources ''CRM Source''. Change or remove them before removing the connection.%', @ExpectedSeverity = NULL, @ExpectedState = NULL;
    EXEC cfg.DeleteConnection @ConnectionId = @ConnectionId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId);
    EXEC tSQLt.AssertEquals @Expected = 1, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test a connection with no source is removed]
AS
BEGIN
    EXEC cfg.AddClient @ClientCode = 'ACME', @DisplayName = N'Acme';
    DECLARE @ConnectionId INT;
    EXEC cfg.AddConnection @ClientCode = 'ACME', @ConnectionName = N'CRM', @ServerName = N'crm-sql01', @AuthenticationMethod = 'Integrated', @ConnectionId = @ConnectionId OUTPUT;

    EXEC cfg.DeleteConnection @ConnectionId = @ConnectionId;

    DECLARE @Remaining INT = (SELECT COUNT(*) FROM cfg.Connection WHERE [ConnectionId] = @ConnectionId);
    EXEC tSQLt.AssertEquals @Expected = 0, @Actual = @Remaining;
END;
GO
CREATE PROCEDURE DeleteTests.[test removing a missing connection is rejected as not found]
AS
BEGIN
    DECLARE @Number INT, @Message NVARCHAR (2048);
    BEGIN TRY
        EXEC cfg.DeleteConnection @ConnectionId = 999999;
    END TRY
    BEGIN CATCH
        SELECT @Number = ERROR_NUMBER(), @Message = ERROR_MESSAGE();
    END CATCH;

    EXEC tSQLt.AssertEquals @Expected = 51904, @Actual = @Number;
    IF @Message NOT LIKE N'%does not exist%'
        EXEC tSQLt.Fail 'Unexpected message: ', @Message;
END;
GO