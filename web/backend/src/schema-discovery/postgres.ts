import pg from 'pg';
import { postgresConfig, type PostgresClient } from '../connection-test/postgres.js';
import type { ConnectionTarget, TestCredential, TestTimeouts } from '../connection-test/types.js';
import { discoveryFromRows } from './rows.js';
import type { SchemaDiscoveryAdapter, SchemaDiscoveryResult } from './types.js';

export const POSTGRES_DISCOVERY_QUERY = `
SELECT database_info."DatabaseName",
       n.nspname AS "SchemaName",
       c.relname AS "TableName",
       a.attname AS "ColumnName",
       format_type(a.atttypid, a.atttypmod) AS "DataType",
       NOT a.attnotnull AS "IsNullable",
       a.attnum::integer AS "OrdinalPosition",
       EXISTS (
         SELECT 1
         FROM pg_catalog.pg_index AS i
         WHERE i.indrelid = c.oid AND i.indisprimary AND a.attnum = ANY (i.indkey)
       ) AS "IsPrimaryKey"
FROM (SELECT current_database() AS "DatabaseName") AS database_info
LEFT JOIN pg_catalog.pg_class AS c ON c.relkind IN ('r', 'p')
  AND NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_depend AS d
    WHERE d.classid = 'pg_catalog.pg_class'::regclass AND d.objid = c.oid AND d.deptype = 'e'
  )
  AND has_table_privilege(c.oid, 'SELECT')
  AND EXISTS (
    SELECT 1 FROM pg_catalog.pg_namespace AS visible_schema
    WHERE visible_schema.oid = c.relnamespace
      AND visible_schema.nspname NOT LIKE 'pg_%'
      AND visible_schema.nspname <> 'information_schema'
      AND has_schema_privilege(visible_schema.oid, 'USAGE')
  )
LEFT JOIN pg_catalog.pg_namespace AS n ON n.oid = c.relnamespace
LEFT JOIN pg_catalog.pg_attribute AS a ON a.attrelid = c.oid
  AND a.attnum > 0
  AND NOT a.attisdropped
ORDER BY n.nspname, c.relname, a.attnum;`;

export type SchemaPostgresClient = PostgresClient;
export type SchemaPostgresClientFactory = (config: pg.ClientConfig) => SchemaPostgresClient;

const createClient: SchemaPostgresClientFactory = (config) => {
  const client = new pg.Client(config);
  client.on('error', () => undefined);
  return client;
};

export function createPostgresDiscoveryAdapter(factory: SchemaPostgresClientFactory = createClient): SchemaDiscoveryAdapter {
  return {
    async discover(target: ConnectionTarget, credential: TestCredential, timeouts: TestTimeouts, signal): Promise<SchemaDiscoveryResult> {
      const client = factory(postgresConfig(target, credential, timeouts, 'Maryam schema discovery'));
      const close = () => client.end().catch(() => undefined);
      const onAbort = () => void close();
      signal.addEventListener('abort', onAbort, { once: true });
      try {
        await client.connect();
        const result = await client.query(POSTGRES_DISCOVERY_QUERY);
        return discoveryFromRows(result.rows);
      } finally {
        signal.removeEventListener('abort', onAbort);
        await close();
      }
    },
  };
}
