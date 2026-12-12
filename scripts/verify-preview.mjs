/* Chromium release verification in the remote build, never on the phone. */
import { execFileSync } from 'node:child_process';
const env = { ...process.env, STUDIO_ROOT: 'dist', PW_BROWSER: 'chromium' };
execFileSync('npm', ['--prefix', 'brand', 'ci'], { stdio: 'inherit' });
execFileSync('npx', ['playwright', 'install', '--with-deps', 'chromium'], { cwd: 'brand', stdio: 'inherit' });
try {
  const output = execFileSync('npm', ['--prefix', 'brand', 'test'], { env, encoding: 'utf8', maxBuffer: 8 * 1024 * 1024 });
  console.log(output);
} catch (error) {
  const output = String(error.stdout || '') + String(error.stderr || '');
  const lines = output.split('\n');
  const failures = new Set();
  lines.forEach((line, i) => { if (/not ok|error:|Error:|fail /i.test(line)) for (let j = Math.max(0, i - 3); j < Math.min(lines.length, i + 35); j++) failures.add(j); });
  console.error([...failures].sort((a, b) => a - b).map((i) => lines[i]).join('\n') || output.slice(-20000));
  process.exit(1);
}
