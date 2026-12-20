// Manages the accounts of the web application:
//   docker-compose exec backend npm run user -- create <username>
// The password is read from standard input without echo on a terminal, or as the first line when piped.
import type sql from 'mssql';
import { createInterface } from 'node:readline';
import { Writable } from 'node:stream';
import { readDatabaseConfig } from '../src/config.js';
import { createDatabasePool } from '../src/database.js';
import { firstLine, runUserCommand, type UserCliIO } from '../src/user-cli.js';
import { createSqlUserAdminStore } from '../src/user-store.js';

function readHidden(prompt: string): Promise<string> {
  return new Promise((resolve, reject) => {
    const muted = new Writable({
      write(_chunk, _encoding, callback) {
        callback();
      },
    });
    const rl = createInterface({ input: process.stdin, output: muted, terminal: true });
    rl.on('SIGINT', () => {
      rl.close();
      process.stdout.write('\n');
      reject(new Error('Cancelled.'));
    });
    process.stdout.write(prompt);
    rl.question('', (answer) => {
      rl.close();
      muted.end();
      process.stdout.write('\n');
      resolve(answer);
    });
  });
}

async function readPipedLine(): Promise<string> {
  process.stdin.setEncoding('utf8');
  let data = '';
  for await (const chunk of process.stdin) {
    data += chunk;
    if (data.includes('\n')) break;
  }
  return firstLine(data);
}

const io: UserCliIO = {
  passwordIsHidden: Boolean(process.stdin.isTTY),
  readHidden: (prompt) => readHidden(prompt),
  readPipedLine,
  write: (text) => process.stdout.write(text),
  writeError: (text) => process.stderr.write(text),
};

const databaseConfig = readDatabaseConfig();
let opened: Promise<sql.ConnectionPool> | undefined;
const store = createSqlUserAdminStore(() => (opened ??= createDatabasePool(databaseConfig)()));

let exitCode = 1;
try {
  exitCode = await runUserCommand(process.argv.slice(2), io, store);
} finally {
  // The connection pool keeps sockets open: close it so the process ends.
  if (opened) {
    await opened.then((pool) => pool.close()).catch(() => {});
  }
}
process.exit(exitCode);
