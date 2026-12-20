import { PasswordValidationError, hashPassword } from './password.js';

export interface UserAdminStore {
  // Returns the new user id.
  addUser(username: string, passwordHash: string): Promise<number>;
  setPassword(username: string, passwordHash: string): Promise<void>;
  setActive(username: string, isActive: boolean): Promise<void>;
}

export interface UserCliIO {
  // True when a person can type a password without it being echoed; false when the password is piped.
  passwordIsHidden: boolean;
  // Reads the password on a TTY without echoing it.
  readHidden(prompt: string): Promise<string>;
  // Reads the first line piped to standard input.
  readPipedLine(): Promise<string>;
  write(text: string): void;
  writeError(text: string): void;
}

const COMMANDS = ['create', 'passwd', 'enable', 'disable'] as const;
type Command = (typeof COMMANDS)[number];

const USAGE = [
  'Usage: npm run user -- <command> <username>',
  '',
  'Commands:',
  '  create <username>   create an account; the password is read from stdin',
  '  passwd <username>   set a new password and end the user\'s sessions',
  '  enable <username>   allow the user to sign in again',
  '  disable <username>  stop sign-in and end every session of the user',
  '',
].join('\n');

function isCommand(value: string): value is Command {
  return (COMMANDS as readonly string[]).includes(value);
}

// Extracts the password from piped input: the first line, without its line ending.
export function firstLine(text: string): string {
  const line = text.split('\n')[0];
  return line.endsWith('\r') ? line.slice(0, -1) : line;
}

function errorMessage(error: unknown): string {
  return error instanceof Error && error.message ? error.message : String(error);
}

// Reads the password from stdin: hidden with a confirmation on a TTY, otherwise the first piped line.
async function readPassword(io: UserCliIO): Promise<string> {
  if (!io.passwordIsHidden) {
    return io.readPipedLine();
  }
  const first = await io.readHidden('Password: ');
  const second = await io.readHidden('Repeat password: ');
  if (first !== second) {
    throw new Error('The two passwords do not match.');
  }
  return first;
}

export async function runUserCommand(args: string[], io: UserCliIO, store: UserAdminStore): Promise<number> {
  const [command, username, ...extra] = args;
  if (!command || !isCommand(command)) {
    io.writeError(command ? `Unknown command "${command}".\n\n${USAGE}` : USAGE);
    return 1;
  }
  if (!username || username.startsWith('-') || extra.length > 0) {
    io.writeError(USAGE);
    return 1;
  }

  try {
    if (command === 'enable' || command === 'disable') {
      await store.setActive(username, command === 'enable');
      io.write(command === 'enable' ? `User '${username}' is now active.\n` : `User '${username}' is now disabled and their sessions were ended.\n`);
      return 0;
    }

    const password = await readPassword(io);
    if (password.length === 0) {
      io.writeError('No password was provided.\n');
      return 1;
    }

    let passwordHash: string;
    try {
      passwordHash = await hashPassword(password);
    } catch (error) {
      if (error instanceof PasswordValidationError) {
        io.writeError(`${error.message}\n`);
        return 1;
      }
      throw error;
    }

    if (command === 'create') {
      const userId = await store.addUser(username, passwordHash);
      io.write(`User '${username}' was created (id ${userId}).\n`);
    } else {
      await store.setPassword(username, passwordHash);
      io.write(`The password of user '${username}' was changed and their sessions were ended.\n`);
    }
    return 0;
  } catch (error) {
    io.writeError(`${errorMessage(error)}\n`);
    return 1;
  }
}
