CREATE ROLE [app_backend];
GO

-- The web backend runs as a member of this role. It reads the configuration and metadata tables directly and
-- changes data only through procedures. The app schema (password hashes, session tokens) is reachable only through
-- its procedures.
GRANT EXECUTE ON SCHEMA::[app] TO [app_backend];
GO
GRANT EXECUTE ON SCHEMA::[cfg] TO [app_backend];
GO
GRANT EXECUTE ON SCHEMA::[meta] TO [app_backend];
GO
GRANT SELECT ON SCHEMA::[cfg] TO [app_backend];
GO
GRANT SELECT ON SCHEMA::[meta] TO [app_backend];
GO
