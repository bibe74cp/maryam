// The outcome of the latest unsaved test of each session, kept in memory so that saving the same values right
// afterwards stores that outcome as the new connection's latest test result. The password is not kept, so the save
// cannot test again, and the browser is not trusted to report an outcome.
//
// An entry holds no secret: a fingerprint of the non-secret values, the outcome (already sanitized) and the time.
// A backend restart loses the entries; the connection is then saved as untested.

import { createHash } from 'node:crypto';
import type { TestOutcome } from './connection-test/types.js';

export interface ConnectionFingerprintValues {
  clientCode: string | null;
  connectionName: string | null;
  databaseEngine: string | null;
  serverName: string | null;
  port: number | null;
  databaseName: string | null;
  authenticationMethod: string | null;
  loginName: string | null;
  credentialRef: string | null;
  requiresEncryption: boolean;
  allowUntrustedCertificate: boolean;
}

export const PENDING_RESULT_TTL_MS = 15 * 60 * 1000;

export interface PendingTestResult {
  fingerprint: string;
  outcome: TestOutcome;
  testedTs: Date;
}

// SHA-256 of the values in a fixed order, so the same values always give the same fingerprint.
export function connectionFingerprint(input: ConnectionFingerprintValues): string {
  const canonical = JSON.stringify([
    input.clientCode,
    input.connectionName,
    input.databaseEngine,
    input.serverName,
    input.port,
    input.databaseName,
    input.authenticationMethod,
    input.loginName,
    input.credentialRef,
    input.requiresEncryption,
    input.allowUntrustedCertificate,
  ]);
  return createHash('sha256').update(canonical, 'utf8').digest('hex');
}

export class PendingTestResults {
  private readonly entries = new Map<string, PendingTestResult>();

  // The clock is also the one the unsaved test is stamped with, so age is always measured on one clock.
  constructor(
    readonly now: () => Date = () => new Date(),
    private readonly ttlMs: number = PENDING_RESULT_TTL_MS,
  ) {}

  // Replaces the session's entry: a session holds at most one.
  remember(sessionTokenHash: Buffer, entry: PendingTestResult): void {
    this.dropExpired();
    this.entries.set(sessionTokenHash.toString('hex'), entry);
  }

  // Removes the session's entry and returns it when it matches the fingerprint and is still fresh.
  take(sessionTokenHash: Buffer, fingerprint: string): PendingTestResult | undefined {
    const key = sessionTokenHash.toString('hex');
    const entry = this.entries.get(key);
    this.entries.delete(key);
    if (!entry || entry.fingerprint !== fingerprint || this.isExpired(entry)) return undefined;
    return entry;
  }

  // For tests: what is held, to show it holds no secret.
  snapshot(): PendingTestResult[] {
    return [...this.entries.values()];
  }

  private isExpired(entry: PendingTestResult): boolean {
    return this.now().getTime() - entry.testedTs.getTime() > this.ttlMs;
  }

  private dropExpired(): void {
    for (const [key, entry] of this.entries) {
      if (this.isExpired(entry)) this.entries.delete(key);
    }
  }
}
