// Draws the installer window's background, at both sizes, into scripts/dmg/background.tiff.
import { execFileSync } from 'node:child_process';
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { chromium } from 'playwright-core';

const page = new URL('../../scripts/dmg/background.html', import.meta.url);
const folder = mkdtempSync(join(tmpdir(), 'whippet-dmg-'));
const browser = await chromium.launch({ channel: 'chrome' });
const files = [];
for (const scale of [1, 2]) {
  const tab = await browser.newPage({ viewport: { width: 660, height: 420 }, deviceScaleFactor: scale });
  await tab.goto(page.href);
  await tab.evaluate(() => document.fonts.ready);
  const path = join(folder, `background-${scale}.png`);
  await tab.screenshot({ path });
  execFileSync('sips', ['-s', 'dpiWidth', String(72 * scale), '-s', 'dpiHeight', String(72 * scale), path], { stdio: 'ignore' });
  files.push(path);
}
await browser.close();
execFileSync('tiffutil', ['-cathidpicheck', ...files, '-out', new URL('../../scripts/dmg/background.tiff', import.meta.url).pathname]);
console.log(folder);
