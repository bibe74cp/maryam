// The connection wizard: four steps rendered by one page (/connections/new), with the non-secret values of the
// other steps carried as hidden fields. The test credential (password, or domain account for Integrated) is
// rendered only on the review step, sent once to the backend and never carried, re-rendered or stored.

import { AUTHENTICATION_METHODS_BY_ENGINE, DATABASE_ENGINES, type TestCredentialFields, type TestOutcome } from './configuration.ts';
import { connectionFormFromRequest, emptyConnectionForm, type ConnectionFormValues } from './crud-forms.ts';
import { fieldRaw, fieldText } from './forms.ts';
import { failureCategoryLabel } from './options.ts';
import { credentialReferenceFromForm } from './vault.ts';

export type WizardStep = 1 | 2 | 3 | 4;

export const WIZARD_STEPS: readonly { step: WizardStep; title: string }[] = [
  { step: 1, title: 'Client, name and engine' },
  { step: 2, title: 'Server and database' },
  { step: 3, title: 'Authentication' },
  { step: 4, title: 'Review, test and save' },
];

// The fields each step edits. Every other value travels as a hidden field.
export const STEP_FIELDS: Record<WizardStep, readonly (keyof ConnectionFormValues)[]> = {
  1: ['clientCode', 'connectionName', 'databaseEngine'],
  2: ['serverName', 'port', 'databaseName', 'requiresEncryption', 'allowUntrustedCertificate'],
  3: ['authenticationMethod', 'loginName', 'credentialRef'],
  4: [],
};

// The fields that hold a test credential. They never appear in a carried or re-rendered value set.
export const TEST_CREDENTIAL_FIELDS = ['password', 'domain', 'windowsUserName'] as const;

export type WizardAction = { kind: 'next' } | { kind: 'back' } | { kind: 'test' } | { kind: 'save' } | { kind: 'goto'; step: WizardStep };

export function parseStep(raw: string | null | undefined): WizardStep {
  const step = Number(raw);
  return step === 2 || step === 3 || step === 4 ? step : 1;
}

// The submit button pressed: next, back, test, save or goto-<step>. Anything else is next.
export function parseAction(raw: string): WizardAction {
  if (raw === 'back' || raw === 'test' || raw === 'save') return { kind: raw };
  const goto = /^goto-([1-4])$/.exec(raw);
  if (goto) return { kind: 'goto', step: parseStep(goto[1]) };
  return { kind: 'next' };
}

export function emptyWizardValues(): ConnectionFormValues {
  return emptyConnectionForm();
}

// Every step posts every value (its own fields visibly, the others hidden), so the values are read the same way
// on each step. Credential fields are not read here.
export function wizardValuesFromRequest(form: FormData): ConnectionFormValues {
  const values = connectionFormFromRequest(form);
  return withoutTestCredential({
    ...values,
    databaseEngine: values.databaseEngine || 'SQL Server',
    credentialRef: credentialReferenceFromForm(form, values.credentialRef),
  });
}

// Returns the values without any test credential field, whatever object they come in.
export function withoutTestCredential<T extends object>(values: T): Omit<T, (typeof TEST_CREDENTIAL_FIELDS)[number]> {
  const copy = { ...values } as Record<string, unknown>;
  for (const name of TEST_CREDENTIAL_FIELDS) delete copy[name];
  return copy as Omit<T, (typeof TEST_CREDENTIAL_FIELDS)[number]>;
}

export interface HiddenField {
  name: string;
  value: string;
}

// The values of the other steps, as hidden fields for the given step. Never a credential.
export function hiddenFields(values: ConnectionFormValues, step: WizardStep): HiddenField[] {
  const own = new Set<string>(STEP_FIELDS[step]);
  const carried = withoutTestCredential(values) as Record<string, string | boolean>;
  return Object.entries(carried)
    .filter(([name]) => !own.has(name))
    .map(([name, value]) => ({ name, value: typeof value === 'boolean' ? String(value) : value }));
}

export function allowedMethods(engine: string): readonly string[] {
  return AUTHENTICATION_METHODS_BY_ENGINE[engine] ?? AUTHENTICATION_METHODS_BY_ENGINE['SQL Server'] ?? [];
}

// The login name and credential reference belong to Secret authentication only, and are refused for the other
// methods; once another method is chosen, they are dropped instead of being sent and refused.
export function normalizeForMethod(values: ConnectionFormValues): ConnectionFormValues {
  return values.authenticationMethod === 'Secret' ? values : { ...values, loginName: '', credentialRef: '' };
}

export interface StepProblem {
  step: WizardStep;
  message: string;
}

// The light checks made when leaving a step forward; the full rules run in SQL on Test and on Save.
export function checkStep(step: WizardStep, values: ConnectionFormValues): StepProblem | undefined {
  if (step === 1) {
    if (values.clientCode === '') return { step, message: 'Choose a client.' };
    if (values.connectionName === '') return { step, message: 'Give the connection a name.' };
    if (!(DATABASE_ENGINES as readonly string[]).includes(values.databaseEngine)) {
      return { step, message: `Database engine '${values.databaseEngine}' is not supported. Use SQL Server or PostgreSQL.` };
    }
  }
  if (step === 2) {
    if (values.serverName === '') return { step, message: 'Give the server name.' };
    if (values.port !== '' && !/^\d+$/.test(values.port)) {
      return { step, message: `Port '${values.port}' is not valid: use a number from 1 to 65535, or leave it empty for the default port.` };
    }
  }
  if (step === 3 && !allowedMethods(values.databaseEngine).includes(values.authenticationMethod)) {
    return {
      step,
      message: `Authentication method '${values.authenticationMethod}' is not allowed for ${values.databaseEngine}. Choose one of the methods offered.`,
    };
  }
  if (step === 3 && values.authenticationMethod === 'Secret' && values.credentialRef.trim() === '') {
    return { step, message: 'Select a saved local secret or enter a credential reference.' };
  }
  return undefined;
}

// The step that owns the value a backend error code names, so the wizard shows the error next to it.
export function stepForErrorCode(code: string | undefined): WizardStep {
  switch (code) {
    case '51020':
    case '51021':
    case '51026':
    case '51027':
      return 1;
    case '51024':
    case '51029':
      return 2;
    case '51022':
    case '51023':
    case '51025':
    case '51028':
    case '51080':
      return 3;
    default:
      return 4;
  }
}

// The fields the review step asks for, by method.
export function credentialFieldsFor(method: string): readonly (typeof TEST_CREDENTIAL_FIELDS)[number][] {
  if (method === 'Secret') return ['password'];
  if (method === 'Integrated') return ['domain', 'windowsUserName', 'password'];
  return [];
}

// Reads the credential typed on the review step, only the fields the method takes. The password is kept exactly
// as typed; it is passed straight to the backend and dropped.
export function testCredentialFromRequest(form: FormData, method: string): TestCredentialFields {
  const credential: TestCredentialFields = {};
  for (const field of credentialFieldsFor(method)) {
    credential[field] = field === 'password' ? fieldRaw(form, field) : fieldText(form, field);
  }
  return credential;
}

// What the review step says above Save about the test result the connection will be saved with.
export function saveNote(outcome: TestOutcome | undefined): string {
  if (!outcome) return 'This connection has not been tested: it will be saved as untested. You can test it later from its page.';
  if (outcome.succeeded) return 'The successful test will be saved with the connection.';
  return `The test failed (${failureCategoryLabel(outcome.category)}). You can still save: the connection will be saved with the failed test result.`;
}
