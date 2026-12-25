// Record addresses and identifier parsing for the configuration pages. Identifiers in page addresses are
// positive whole numbers; anything else is answered as a missing record.

export function parseId(raw: string | null | undefined): number | undefined {
  if (typeof raw !== 'string' || !/^[1-9]\d{0,9}$/.test(raw)) return undefined;
  const id = Number(raw);
  return Number.isSafeInteger(id) ? id : undefined;
}

export interface RecordPaths {
  list: string;
  detail(id: number): string;
  edit(id: number): string;
  remove(id: number): string;
}

function recordPaths(base: string): RecordPaths {
  return {
    list: base,
    detail: (id) => `${base}/${id}`,
    edit: (id) => `${base}/${id}/edit`,
    remove: (id) => `${base}/${id}/delete`,
  };
}

export const clientPaths = recordPaths('/clients');
export const serverPaths = recordPaths('/servers');
export const clientDatabasePaths = recordPaths('/client-databases');
export const connectionPaths = {
  ...recordPaths('/connections'),
  tables: (id: number) => `/connections/${id}/tables`,
};

export const vaultPaths = {
  list: '/vault',
  delete: (name: string) => `/vault/${encodeURIComponent(name)}/delete`,
};

// Environments are fixed and identified by their code (DEV, QA or PROD); they can only be viewed and edited.
export const environmentPaths = {
  list: '/environments',
  detail: (code: string) => `/environments/${encodeURIComponent(code)}`,
  edit: (code: string) => `/environments/${encodeURIComponent(code)}/edit`,
};
