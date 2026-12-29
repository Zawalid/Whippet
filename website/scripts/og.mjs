// Renders scripts/og.html to public/og.png (1200x630) with the system Chrome.
// The dog is taken from the built home page, so build first: npm run build && npm run og
import { chromium } from 'playwright-core';
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';

const here = (path) => fileURLToPath(new URL(path, import.meta.url));
const browser = await chromium.launch({ channel: 'chrome' });
const page = await browser.newPage({ viewport: { width: 1200, height: 630 }, deviceScaleFactor: 1 });
await page.goto('file://' + here('./og.html'));
const dog = readFileSync(here('../dist/index.html'), 'utf8').match(/<svg class="dog"[\s\S]*?<\/svg>/)?.[0];
if (!dog) throw new Error('The home page has no dog. Build the site first.');
await page.evaluate((svg) => document.body.insertAdjacentHTML('afterbegin', svg), dog);
await page.evaluate(() => document.fonts.ready);
await page.waitForTimeout(300);
await page.screenshot({ path: here('../public/og.png') });
console.log('wrote public/og.png');
await browser.close();
