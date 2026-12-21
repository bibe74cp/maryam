// How a connection's test results read on the pages.

import type { ConnectionTestResult } from './configuration.ts';
import { failureCategoryLabel } from './options.ts';

// "2026-12-21 10:11 UTC": the stored time is UTC, and the pages say so rather than guess the reader's zone.
export function formatTestedTs(iso: string): string {
  const date = new Date(iso);
  if (Number.isNaN(date.getTime())) return iso;
  return `${date.toISOString().slice(0, 16).replace('T', ' ')} UTC`;
}

export type LatestTestState = 'untested' | 'succeeded' | 'failed';

export interface LatestTestSummary {
  state: LatestTestState;
  // Short, for the list: "Not tested", "Succeeded" or "Failed: Login failed".
  label: string;
}

export function latestTestSummary(lastTest: ConnectionTestResult | null): LatestTestSummary {
  if (!lastTest) return { state: 'untested', label: 'Not tested' };
  if (lastTest.status === 'Succeeded') return { state: 'succeeded', label: 'Succeeded' };
  return { state: 'failed', label: `Failed: ${failureCategoryLabel(lastTest.failureCategory)}` };
}

// Managed identity connections cannot be tested yet; the pages say so instead of offering a test.
export function isTestable(authenticationMethod: string): boolean {
  return authenticationMethod === 'Secret' || authenticationMethod === 'Integrated';
}
