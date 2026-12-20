// Form value normalization: text fields are trimmed, optional fields left empty become null so the
// procedure applies its own rule, and whole numbers arrive as ints or null.

// The value exactly as submitted, for fields such as passwords where spaces matter.
export function fieldRaw(form: FormData, name: string): string {
  const value = form.get(name);
  return typeof value === 'string' ? value : '';
}

export function fieldText(form: FormData, name: string): string {
  return fieldRaw(form, name).trim();
}

export function fieldNullableText(form: FormData, name: string): string | null {
  const value = fieldText(form, name);
  return value === '' ? null : value;
}

export function parseInteger(value: string): number | null {
  const trimmed = value.trim();
  return /^-?\d+$/.test(trimmed) ? Number(trimmed) : null;
}

export function fieldInteger(form: FormData, name: string): number | null {
  return parseInteger(fieldText(form, name));
}
