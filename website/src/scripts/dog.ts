import { corners, edge, folds } from '../data/dog';

// Folds the sheet of paper into the dog once, then lets the light follow the pointer.
const dog = document.getElementById('dog'), title = document.getElementById('fetch');
const isStill = matchMedia('(prefers-reduced-motion: reduce)').matches;
if (dog && title && !isStill) {
  type Color = [number, number, number];
  const hex = (c: string): Color => [parseInt(c.slice(1, 3), 16), parseInt(c.slice(3, 5), 16), parseInt(c.slice(5, 7), 16)];
  const mix = (a: Color, b: Color, t: number): Color => [0, 1, 2].map((i) => Math.round((a[i] ?? 0) + ((b[i] ?? 0) - (a[i] ?? 0)) * t)) as Color;
  const ease = (t: number) => 1 - Math.pow(1 - Math.min(1, Math.max(0, t)), 3);
  // Beside the title the flat sheet starts lower, clear of the bar.
  const down = innerWidth > 900 ? 110 : 60, paper = hex('#fdf6ea');
  const shapes = [...dog.querySelectorAll<SVGPolygonElement>('[data-fold]')], parts = [...folds.filter((f) => f.behindFile), ...folds.filter((f) => !f.behindFile)].map((f, i) => ({ ...f, rgb: hex(f.color), e: shapes[i] }));
  const flat = dog.querySelector<SVGPolygonElement>('[data-flat]'), eye = dog.querySelector<SVGPolygonElement>('[data-eye]'), file = dog.querySelector<SVGGElement>('[data-file]');
  let light: [number, number] = [0, 0], isReady = false, isAsked = false;
  const place = (n: string, t: number) => {
    const [x, y, u, v] = corners[n] ?? [0, 0, 0, 0], k = ease(t * 1.6 - ((1100 - y) / 1100) * 0.6);
    return `${(u + (x - u) * k).toFixed(1)},${(v + down + (y - v - down) * k).toFixed(1)}`;
  };
  const fold = (t: number) => {
    const k = ease(t * 1.25);
    for (const p of parts) {
      const lit = (p.x * light[0] + p.y * light[1]) * 0.16, color = `rgb(${mix(mix(paper, p.rgb, k), lit > 0 ? [255, 255, 255] : [70, 35, 8], Math.abs(lit)).join()})`;
      p.e?.setAttribute('points', [...p.at].map((n) => place(n, t)).join(' '));
      p.e?.setAttribute('fill', color);
      p.e?.setAttribute('stroke', k < 0.98 ? '#e3c9a4' : color);
    }
    flat?.setAttribute('opacity', String(Math.max(0, 1 - t * 4)));
    eye?.setAttribute('opacity', t > 0.8 ? '1' : '0');
    const g = ease((t - 0.72) / 0.28);
    file?.setAttribute('opacity', g ? '1' : '0');
    file?.setAttribute('transform', `translate(${(1 - g) * 420} ${(1 - g) * -160}) rotate(${5 + (1 - g) * 30} 760 470)`);
  };
  const isFirst = scrollY < 40 && !location.hash;
  if (isFirst) {
    flat?.setAttribute('points', [...edge].map((n) => place(n, 0)).join(' '));
    fold(0);
    const from = performance.now() + 450;
    const step = (now: number) => {
      const t = Math.min(1, Math.max(0, (now - from) / 1500));
      fold(t);
      title.style.fontStretch = `${94 - 18 * ease(t * 1.3)}%`;
      if (t < 1) requestAnimationFrame(step); else isReady = true;
    };
    requestAnimationFrame(step);
  } else isReady = true;
  addEventListener('pointermove', (e) => {
    if (!isReady || isAsked || scrollY > innerHeight) return;
    isAsked = true;
    requestAnimationFrame(() => { isAsked = false; light = [(e.clientX / innerWidth) * 2 - 1, (e.clientY / innerHeight) * 2 - 1]; fold(1); });
  }, { passive: true });
}
document.documentElement.classList.remove('folding');
