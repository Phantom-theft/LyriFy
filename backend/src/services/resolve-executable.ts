import { execFileSync } from 'node:child_process';
import { accessSync, constants } from 'node:fs';
import { delimiter, isAbsolute, join } from 'node:path';

/**
 * Resolve a CLI name to an absolute path.
 *
 * On Windows, Node's `spawn(name, { shell: false })` only searches
 * `process.env.PATH`. Winget installs (like yt-dlp) often live on the
 * User PATH, which some IDE/agent shells never inherit. We therefore
 * also search Machine + User PATH from the registry.
 */
export function resolveExecutable(
  command: string,
  env: NodeJS.ProcessEnv = process.env,
): string | null {
  const trimmed = command.trim();
  if (!trimmed) return null;

  if (isAbsolute(trimmed) || trimmed.includes('/') || trimmed.includes('\\')) {
    return isRunnable(trimmed) ? trimmed : null;
  }

  const extensions = windowsExtensions(env);
  for (const dir of searchPathDirs(env)) {
    for (const candidate of candidatesFor(dir, trimmed, extensions)) {
      if (isRunnable(candidate)) {
        return candidate;
      }
    }
  }

  return null;
}

function searchPathDirs(env: NodeJS.ProcessEnv): string[] {
  const seen = new Set<string>();
  const dirs: string[] = [];

  const add = (raw?: string | null) => {
    if (!raw) return;
    for (const part of raw.split(delimiter)) {
      const expanded = expandEnvVars(part.trim(), env);
      if (!expanded || seen.has(expanded.toLowerCase())) continue;
      seen.add(expanded.toLowerCase());
      dirs.push(expanded);
    }
  };

  add(env.PATH);
  add(env.Path);

  if (process.platform === 'win32') {
    add(readWindowsPath('Machine'));
    add(readWindowsPath('User'));
  }

  return dirs;
}

function windowsExtensions(env: NodeJS.ProcessEnv): string[] {
  if (process.platform !== 'win32') return [''];
  const pathext = env.PATHEXT ?? '.EXE;.CMD;.BAT;.COM';
  return [
    '',
    ...pathext
      .split(';')
      .map((ext) => ext.trim())
      .filter(Boolean),
  ];
}

function candidatesFor(
  dir: string,
  command: string,
  extensions: string[],
): string[] {
  const out: string[] = [];
  for (const ext of extensions) {
    if (!ext) {
      out.push(join(dir, command));
      continue;
    }
    if (command.toLowerCase().endsWith(ext.toLowerCase())) {
      out.push(join(dir, command));
    } else {
      out.push(join(dir, `${command}${ext}`));
    }
  }
  return out;
}

function isRunnable(filePath: string): boolean {
  try {
    accessSync(filePath, constants.F_OK);
    return true;
  } catch {
    return false;
  }
}

function expandEnvVars(value: string, env: NodeJS.ProcessEnv): string {
  return value.replace(/%([^%]+)%/g, (_, name: string) => env[name] ?? '');
}

function readWindowsPath(scope: 'User' | 'Machine'): string {
  const key =
    scope === 'User'
      ? 'HKCU\\Environment'
      : 'HKLM\\SYSTEM\\CurrentControlSet\\Control\\Session Manager\\Environment';

  try {
    const output = execFileSync('reg.exe', ['query', key, '/v', 'Path'], {
      encoding: 'utf8',
      windowsHide: true,
    });
    const match = output.match(/Path\s+REG_(?:EXPAND_)?SZ\s+(.+)/i);
    return match?.[1]?.trim() ?? '';
  } catch {
    return '';
  }
}
