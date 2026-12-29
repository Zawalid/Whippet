import type { APIRoute } from 'astro';
import { alfred, compared, jobs } from '../data/compare';
import { groups } from '../data/features';
import { guides } from '../data/guides';
import { links, release, site } from '../data/site';

/** A short plain-text guide to the site for language models, built from the same records as the pages. */
export const GET: APIRoute = () => {
  const lines = [
    `# ${site.name}`, '', `> ${site.description} A native macOS app made by Walid Zakan.`, '', '## Key facts', '',
    '- What it is: a file launcher for the Mac. Option-Space opens it in any app.',
    `- Status: ${release ? `version ${release.version}` : 'the first version is not published yet'}. For macOS ${site.minimumMacOS} or later.`,
    `- Price: free and open source under the MIT license. Code: ${links.source}`,
    '- Privacy: the app connects to nothing. What it knows about your files stays on the Mac. This site uses no cookies and no analytics.',
    '- Scripts and commands run in Warp. No other terminal is supported yet.', `- Maker: Walid Zakan (${links.author}).`, '',
    ...groups.flatMap((g) => [`## ${g.title}`, '', ...g.features.map((f) => `- ${f.title}: ${f.text}`), '']),
    `## Compared with Spotlight and Raycast (${compared})`, '', ...jobs.map((j) => `- ${j.job}. Spotlight: ${j.spotlight}. Raycast: ${j.raycast}. Whippet: ${j.whippet}.`), `- ${alfred}`, '',
    '## Pages', '', `- [Home](${site.url}/)`, `- [Every feature](${site.url}/features/)`, `- [Download](${site.url}/download/)`, `- [Privacy](${site.url}/privacy/)`, ...guides.map((g) => `- [${g.title}](${site.url}/guides/${g.slug}/): ${g.lead}`), '',
  ];
  return new Response(lines.join('\n'), { headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
};
