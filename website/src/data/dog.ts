/** The dog of the icon as a sheet of paper. Each corner: where it is on the dog, then where it was on the flat sheet. */
export const corners: Record<string, [number, number, number, number]> = {
  K: [436, 232, 420, 120], B: [610, 316, 700, 120], M: [640, 470, 640, 420], T: [556, 614, 900, 900], J: [444, 540, 480, 560], Q: [380, 430, 330, 460],
  P: [318, 356, 120, 520], E: [160, 472, 120, 330], X: [286, 304, 120, 120], C: [856, 520, 900, 620], U: [296, 590, 120, 700], S: [330, 1120, 320, 900],
  L: [90, 1120, 120, 900], V: [500, 1120, 520, 900], R: [681, 1120, 700, 900], a: [866, 434, 900, 120], b: [912, 458, 900, 300], c: [888, 494, 900, 420],
  d: [850, 474, 800, 360], m: [400, 440, 400, 507],
};
/** Its folds from back to front, with their color and the way they face. The file it carries goes between the two jaws. */
export const folds: { at: string; color: string; x: number; y: number; behindFile: boolean }[] = [
  ['PQJSLU', '#c9a878', -0.8, 0.3, true], ['JVS', '#dcc198', -0.2, 0.5, true], ['JTRV', '#efdfc0', 0.7, 0.3, true], ['PKQ', '#e6cfa6', -0.6, -0.2, true],
  ['JMT', '#d2b384', 0.1, 0.9, true], ['MdcCT', '#ecd8b4', 0.5, 0.7, true], ['QKmJ', '#dcc198', -0.5, 0.2, false], ['KBMJQ', '#fcf3e2', -0.1, -0.7, false],
  ['BadM', '#ffffff', 0.4, -0.8, false], ['KXE', '#a86d3e', -0.6, -0.7, false], ['KEQ', '#7a471f', -0.4, 0.4, false], ['abcd', '#15241f', 0.8, 0, false],
].map(([at, color, x, y, behindFile]) => ({ at: String(at), color: String(color), x: Number(x), y: Number(y), behindFile: Boolean(behindFile) }));
export const edge = 'EXKBabcCTRVSLUP';
export const points = (at: string, isFlat = false) => [...at].map((n) => corners[n].slice(isFlat ? 2 : 0, isFlat ? 4 : 2).join()).join(' ');
