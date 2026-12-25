import type { FastifyInstance, FastifyReply } from 'fastify';
import type { ConfigurationStore } from './configuration.js';
import { jsonBody } from './configuration-routes.js';
import {
  isValidLocalSecretName,
  localSecretReference,
  MAX_SECRET_BYTES,
  VaultInputError,
  VaultSecretNotFoundError,
  VaultUnavailableError,
  type LocalSecretVault,
} from './local-secret-vault.js';

const INVALID_NAME = 'Secret name must contain 1 to 128 letters, numbers, dots, underscores or hyphens.';
const INVALID_VALUE = `Secret value must be text of 1 to ${MAX_SECRET_BYTES} UTF-8 bytes.`;

function vaultError(reply: FastifyReply, error: unknown): FastifyReply {
  if (error instanceof VaultSecretNotFoundError) return reply.code(404).send({ error: error.message });
  if (error instanceof VaultInputError) return reply.code(400).send({ error: error.message });
  if (error instanceof VaultUnavailableError) return reply.code(503).send({ error: error.message });
  throw error;
}

export function registerLocalSecretVaultRoutes(
  app: FastifyInstance,
  vault: LocalSecretVault,
  configurationStore: ConfigurationStore,
): void {
  app.get('/api/vault/secrets', async (_request, reply) => {
    try {
      return await vault.list();
    } catch (error) {
      return vaultError(reply, error);
    }
  });

  app.put('/api/vault/secrets/:name', async (request, reply) => {
    const { name } = request.params as { name: string };
    if (!isValidLocalSecretName(name)) return reply.code(400).send({ error: INVALID_NAME });
    const value = jsonBody(request).value;
    if (
      typeof value !== 'string' ||
      value.length === 0 ||
      Buffer.byteLength(value, 'utf8') > MAX_SECRET_BYTES
    ) {
      return reply.code(400).send({ error: INVALID_VALUE });
    }
    try {
      return await vault.save(name, value);
    } catch (error) {
      return vaultError(reply, error);
    }
  });

  app.delete('/api/vault/secrets/:name', async (request, reply) => {
    const { name } = request.params as { name: string };
    if (!isValidLocalSecretName(name)) return reply.code(400).send({ error: INVALID_NAME });
    const reference = localSecretReference(name);
    try {
      const connections = await configurationStore.listConnections();
      const inUse = connections
        .filter((connection) => connection.credentialRef === reference)
        .map(({ connectionId, connectionName }) => ({ connectionId, connectionName }));
      if (inUse.length > 0) {
        return reply.code(409).send({
          error: 'The secret is referenced by saved connections. Change those references before deleting it.',
          connections: inUse,
        });
      }
      if (!(await vault.delete(name))) return reply.code(404).send({ error: 'The local secret was not found.' });
      return { ok: true };
    } catch (error) {
      return vaultError(reply, error);
    }
  });
}
