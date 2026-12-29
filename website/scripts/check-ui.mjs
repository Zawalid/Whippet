// Uses the built site the way a visitor would: the fold at the top, the things to type, the pleats, the grid, renaming, the
// list of actions, the sheets of the projects, every feature, the keyboard and reduced motion. Fails if anything does not answer.
//   npm run build && npx astro preview --port 4321 &   then   node scripts/check-ui.mjs [http://localhost:4321]
import { chromium, firefox, webkit } from 'playwright-core';

const base = (process.argv[2] ?? 'http://localhost:4321').replace(/\/$/, '');
// BROWSER=webkit or BROWSER=firefox checks Safari's or Firefox's engine instead of Chrome.
const other = { webkit, firefox }[process.env.BROWSER ?? ''];
const browser = other ? await other.launch() : await chromium.launch({ channel: 'chrome' });
const problems = [];
let checks = 0;
const check = (name, isRight, saw = '') => { checks += 1; if (!isRight) problems.push(`${name}${saw === '' ? '' : `: ${saw}`}`); };
const open = async (path, options = {}) => {
  const context = await browser.newContext({ viewport: { width: 1440, height: 900 }, ...options }), page = await context.newPage();
  page.on('pageerror', (e) => check(`${path} error`, false, e));
  page.on('request', (r) => { if (!r.url().startsWith(base) && !r.url().startsWith('data:')) check(`${path} asks another site`, false, r.url()); });
  await page.goto(base + path, { waitUntil: 'load' });
  return page;
};
const to = (page, selector, gap = 90) => page.evaluate(([s, g]) => { scrollTo({ top: document.querySelector(s).getBoundingClientRect().top + scrollY - g, behavior: 'instant' }); }, [selector, gap]);

await Promise.all([
  (async () => {
    const page = await open('/');
    const nose = () => page.locator('#dog [data-fold]').last().getAttribute('points');
    const early = await nose();
    await page.waitForTimeout(2400);
    check('the paper folds into the dog', early !== await nose() && (await nose())?.startsWith('866.0,434.0'), await nose());
    check('the dog is shown', await page.locator('#dog').evaluate((e) => getComputedStyle(e).visibility) === 'visible');
    check('the title ends narrow', await page.locator('#fetch').evaluate((e) => e.style.fontStretch) === '76%');
    const color = () => page.locator('#dog [data-fold]').first().getAttribute('fill'), before = await color();
    await page.mouse.move(80, 800); await page.waitForTimeout(150);
    check('the light follows the pointer', before !== await color());
    const typed = page.locator('.ask li button'), count = await typed.count(), seen = new Set();
    for (let i = 0; i < count; i += 1) {
      await typed.nth(i).click(); await page.waitForTimeout(700);
      check(`typing ${i} is chosen`, await page.locator('.ask li').nth(i).evaluate((e) => e.classList.contains('on')));
      check(`one answer for ${i}`, await page.locator('.ask .panel.on').count() === 1);
      seen.add(await page.locator('.ask .panel.on').getAttribute('src'));
    }
    check('every thing typed has its own answer', seen.size === count, seen.size);
  })(),
  (async () => {
    const page = await open('/');
    await to(page, '.pleats');
    const pleats = page.locator('.pleat');
    for (let i = await pleats.count() - 1; i >= 0; i -= 1) { await pleats.nth(i).focus(); await page.keyboard.press('Enter'); check(`pleat ${i} opens with the keyboard`, await pleats.nth(i).getAttribute('aria-pressed') === 'true' && await page.locator('.pleat.on').count() === 1); }
    await to(page, '[data-both]', 40);
    const range = page.locator('[data-both] input'), at = () => page.locator('[data-both]').evaluate((e) => e.style.getPropertyValue('--at'));
    await range.focus(); await page.keyboard.press('ArrowRight'); check('the fold moves with the keyboard', await at() === '57%', await at());
    const box = await range.boundingBox();
    await page.mouse.move(box.x + box.width * 0.57, box.y + 200); await page.mouse.down(); await page.mouse.move(box.x + box.width * 0.2, box.y + 200, { steps: 6 }); await page.mouse.up();
    check('the fold can be dragged', parseInt(await at()) < 25, await at());
    await to(page, '[data-names]', 200); await page.waitForTimeout(1800);
    check('the names change by themselves once', await page.locator('[data-names]').evaluate((e) => e.classList.contains('named')));
    const shown = () => page.locator('[data-names] li').evaluateAll((l) => l.map((e) => [...e.children].filter((s) => getComputedStyle(s).opacity === '1').map((s) => s.className).join()).join(' '));
    check('only the new names show', await shown() === 'new new new new new new', await shown());
    await page.locator('[data-rename]').click(); check('and go back', await page.locator('[data-rename]').innerText() === 'Rename 6');
    const things = page.locator('.things li button'), texts = new Set();
    for (let i = 0; i < await things.count(); i += 1) { await things.nth(i).click(); texts.add(await page.locator('.shown .lead').innerText()); check(`action ${i} shows its picture`, await page.locator('.pile .panel').nth(i).evaluate((e) => e.classList.contains('on'))); }
    check('every action says what it does', texts.size === await things.count(), texts.size);
    await to(page, '[data-wall]', 0); await page.waitForTimeout(200);
    const links = page.locator('[data-wall] a');
    await links.nth(4).hover(); await page.waitForTimeout(500);
    const peek = await page.locator('.peek').evaluate((e) => ({ on: e.classList.contains('on'), box: e.getBoundingClientRect().toJSON(), width: e.naturalWidth }));
    check('pointing at a feature shows it', peek.on && peek.width > 0 && peek.box.top >= 0 && peek.box.right <= 1440 && peek.box.bottom <= 900, JSON.stringify(peek));
    await links.nth(4).click(); await page.waitForURL('**/features/#*'); await page.waitForTimeout(150);
    check('and opens it on the features page', await page.evaluate(() => { const e = document.querySelector(location.hash); const top = e?.getBoundingClientRect().top ?? -1; return top >= 0 && top < innerHeight; }));
  })(),
  (async () => {
    const page = await open('/features/');
    const { broken, cut } = await page.evaluate(async () => {
      const images = [...document.images]; images.forEach((i) => { i.loading = 'eager'; });
      await Promise.all(images.map((i) => i.decode().catch(() => 0)));
      return { broken: images.filter((i) => !i.naturalWidth).map((i) => i.src), cut: images.filter((i) => i.naturalWidth && Math.abs(i.width / i.height - i.naturalWidth / i.naturalHeight) > 0.02).map((i) => `${i.src} ${i.width}x${i.height}`) };
    });
    check('every picture loads', !broken.length, broken.join(' ')); check('no picture is squeezed', !cut.length, cut.join(' '));
    const home = await open('/'), wanted = await home.locator('[data-wall] a').evaluateAll((l) => l.map((a) => a.hash)), ids = await page.evaluate(() => [...document.querySelectorAll('[id]')].map((e) => `#${e.id}`));
    check('every feature on the home page is on the features page', wanted.every((h) => ids.includes(h)), wanted.filter((h) => !ids.includes(h)).join());
    for (const width of [1440, 1100, 820, 375]) for (const p of [page, home]) { await p.setViewportSize({ width, height: 900 }); const over = await p.evaluate(() => document.documentElement.scrollWidth - document.documentElement.clientWidth); check(`nothing scrolls sideways at ${width}`, over <= 0, over); }
  })(),
  (async () => {
    const page = await open('/', { reducedMotion: 'reduce' });
    check('without motion the dog is there at once', (await page.locator('#dog [data-fold]').last().getAttribute('points'))?.startsWith('866,434'));
    // Safari only goes to links with Option held, unless its settings say otherwise.
    await page.keyboard.press(process.env.BROWSER === 'webkit' ? 'Alt+Tab' : 'Tab'); check('the first Tab offers to skip', await page.evaluate(() => document.activeElement?.className) === 'skip');
    const rows = await page.locator('#compare tbody tr').evaluateAll((l) => l.map((r) => [...r.children].every((c) => c.innerText.trim()) && r.children.length === 4));
    check('every row of the comparison is full', rows.length > 5 && rows.every(Boolean), rows.join());
    const plain = await open('/', { javaScriptEnabled: false });
    check('without scripts the dog and all the words are there', await plain.locator('#dog').isVisible() && (await plain.locator('[data-wall] a').count()) > 40);
  })(),
]);
await browser.close();
if (problems.length) { console.log(`${problems.length} of ${checks} failed:`); problems.forEach((p) => console.log(' - ' + p)); process.exit(1); }
console.log(`OK: ${checks} checks.`);
