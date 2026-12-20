import assert from 'node:assert/strict';
import { test } from 'node:test';
import { fieldInteger, fieldNullableText, fieldRaw, fieldText, parseInteger } from './forms.ts';

function form(entries: Record<string, string>): FormData {
  const data = new FormData();
  for (const [name, value] of Object.entries(entries)) data.set(name, value);
  return data;
}

test('text values are trimmed and missing fields read as empty', () => {
  assert.equal(fieldText(form({ clientCode: '  acme  ' }), 'clientCode'), 'acme');
  assert.equal(fieldText(form({}), 'clientCode'), '');
});

test('raw values keep their spaces, for passwords', () => {
  assert.equal(fieldRaw(form({ password: ' pass word ' }), 'password'), ' pass word ');
  assert.equal(fieldRaw(form({}), 'password'), '');
});

test('empty optional fields become null', () => {
  assert.equal(fieldNullableText(form({ environmentCode: '  ' }), 'environmentCode'), null);
  assert.equal(fieldNullableText(form({ environmentCode: 'DEV' }), 'environmentCode'), 'DEV');
  assert.equal(fieldNullableText(form({}), 'environmentCode'), null);
});

test('whole numbers are read, anything else is null so the procedure reports it', () => {
  assert.equal(fieldInteger(form({ sortOrder: '2' }), 'sortOrder'), 2);
  assert.equal(fieldInteger(form({ sortOrder: ' 3 ' }), 'sortOrder'), 3);
  assert.equal(fieldInteger(form({ sortOrder: '2.5' }), 'sortOrder'), null);
  assert.equal(fieldInteger(form({ sortOrder: 'two' }), 'sortOrder'), null);
  assert.equal(fieldInteger(form({}), 'sortOrder'), null);
});

test('a whole number typed in a form field is read the same way', () => {
  assert.equal(parseInteger(' 4 '), 4);
  assert.equal(parseInteger('0'), 0);
  assert.equal(parseInteger('4.2'), null);
  assert.equal(parseInteger('four'), null);
  assert.equal(parseInteger(''), null);
});
