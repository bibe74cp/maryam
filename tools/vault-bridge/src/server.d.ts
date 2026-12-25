import type { Server } from 'node:http';

export interface CredentialStore {
  list(): Array<{ name: string; reference: string }>;
  save(name: string, value: string): { name: string; reference: string };
  resolve(name: string): string | undefined;
  delete(name: string): boolean;
}

export function createVaultBridgeServer(options: { store?: CredentialStore; token: string }): Server;
