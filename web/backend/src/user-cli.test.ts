import assert from 'node:assert/strict';
import test from 'node:test';
import { verifyPassword } from './password.js';
import { firstLine, runUserCommand, type UserAdminStore, type UserCliIO } from './user-cli.js';

function fakeIo({ hidden = false, hiddenAnswers = [], piped = '' }: { hidden?: boolean; hiddenAnswers?: string[]; piped?: string } = {}) {
  const stdout: string[] = [];
  const stderr: string[] = [];
  let readCount = 0;
  const io: UserCliIO = {
    passwordIsHidden: hidden,
    async readHidden() {
      return hiddenAnswers[readCount++] ?? '';
    },
    async readPipedLine() {
      return firstLine(piped);
    },
    write: (text) => stdout.push(text),
    writeError: (text) => stderr.push(text),
  };
  return {
    io,
    get stdout() {
      return stdout.join('');
    },
    get stderr() {
      return stderr.join('');
    },
  };
}

function fakeStore({ failWith }: { failWith?: Error } = {}) {
  const calls: { method: string; username: string; value?: string | boolean }[] = [];
  let nextUserId = 7;
  const store: UserAdminStore = {
    async addUser(username, passwordHash) {
      if (failWith) throw failWith;
      calls.push({ method: 'addUser', username, value: passwordHash });
      return nextUserId++;
    },
    async setPassword(username, passwordHash) {
      if (failWith) throw failWith;
      calls.push({ method: 'setPassword', username, value: passwordHash });
    },
    async setActive(username, isActive) {
      if (failWith) throw failWith;
      calls.push({ method: 'setActive', username, value: isActive });
    },
  };
  return { store, calls };
}

const VALID_PASSWORD = 'correct horse battery';

test('prints usage and fails on an unknown or missing command', async () => {
  for (const args of [[], ['frobnicate', 'alice'], ['create'], ['create', 'alice', 'extra']]) {
    const env = fakeIo({ piped: VALID_PASSWORD });
    const { store, calls } = fakeStore();
    assert.equal(await runUserCommand(args, env.io, store), 1);
    assert.match(env.stderr, /Usage: npm run user -- <command> <username>/);
    assert.equal(calls.length, 0);
  }
});

test('create hashes the piped password and never echoes it', async () => {
  const env = fakeIo({ piped: `${VALID_PASSWORD}\r\nignored` });
  const { store, calls } = fakeStore();
  assert.equal(await runUserCommand(['create', 'alice'], env.io, store), 0);

  assert.equal(calls.length, 1);
  assert.equal(calls[0].method, 'addUser');
  assert.equal(calls[0].username, 'alice');
  const storedHash = String(calls[0].value);
  assert.notEqual(storedHash, VALID_PASSWORD);
  assert.equal(await verifyPassword(VALID_PASSWORD, storedHash), true);
  assert.match(env.stdout, /alice/);
  assert.match(env.stdout, /7/);
  assert.ok(!(env.stdout + env.stderr).includes(VALID_PASSWORD));
  assert.ok(!(env.stdout + env.stderr).includes(storedHash));
  assert.equal(env.stderr, '');
});

test('passwd rejects a mismatched confirmation on a terminal without touching the store', async () => {
  const env = fakeIo({ hidden: true, hiddenAnswers: [VALID_PASSWORD, 'something else!!'] });
  const { store, calls } = fakeStore();
  assert.equal(await runUserCommand(['passwd', 'alice'], env.io, store), 1);
  assert.match(env.stderr, /do not match/);
  assert.equal(calls.length, 0);
});

test('passwd with matching confirmation replaces the stored hash', async () => {
  const env = fakeIo({ hidden: true, hiddenAnswers: ['another long secret', 'another long secret'] });
  const { store, calls } = fakeStore();
  assert.equal(await runUserCommand(['passwd', 'alice'], env.io, store), 0);
  assert.equal(calls.length, 1);
  assert.equal(calls[0].method, 'setPassword');
  assert.equal(await verifyPassword('another long secret', String(calls[0].value)), true);
  assert.ok(!(env.stdout + env.stderr).includes('another long secret'));
});

test('rejects a short password with the minimum length message', async () => {
  const env = fakeIo({ piped: 'too short\n' });
  const { store, calls } = fakeStore();
  assert.equal(await runUserCommand(['create', 'alice'], env.io, store), 1);
  assert.match(env.stderr, /12/);
  assert.equal(calls.length, 0);
});

test('rejects an empty piped password', async () => {
  const env = fakeIo({ piped: '' });
  const { store, calls } = fakeStore();
  assert.equal(await runUserCommand(['create', 'alice'], env.io, store), 1);
  assert.match(env.stderr, /No password/);
  assert.equal(calls.length, 0);
});

test('enable and disable toggle the account without asking for a password', async () => {
  const disableEnv = fakeIo();
  const disable = fakeStore();
  assert.equal(await runUserCommand(['disable', 'alice'], disableEnv.io, disable.store), 0);
  assert.deepEqual(disable.calls, [{ method: 'setActive', username: 'alice', value: false }]);

  const enableEnv = fakeIo();
  const enable = fakeStore();
  assert.equal(await runUserCommand(['enable', 'alice'], enableEnv.io, enable.store), 0);
  assert.deepEqual(enable.calls, [{ method: 'setActive', username: 'alice', value: true }]);
});

test('prints the procedure error message and returns a non-zero exit code', async () => {
  const env = fakeIo({ piped: VALID_PASSWORD });
  const { store } = fakeStore({ failWith: new Error("Username 'alice' is already in use.") });
  assert.equal(await runUserCommand(['create', 'alice'], env.io, store), 1);
  assert.match(env.stderr, /Username 'alice' is already in use\./);
  assert.equal(env.stdout, '');
});
