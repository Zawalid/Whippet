import type { APIRoute } from 'astro';
import { guides } from '../data/guides';
import { site } from '../data/site';

/** Every public page. */
export const GET: APIRoute = () => {
  const paths = ['/', '/features/', '/download/', '/privacy/', ...guides.map((g) => `/guides/${g.slug}/`)];
  const urls = paths.map((p) => `  <url>\n    <loc>${new URL(p, site.url)}</loc>\n    <lastmod>${site.updated}</lastmod>\n  </url>`);
  return new Response(`<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">\n${urls.join('\n')}\n</urlset>\n`, { headers: { 'Content-Type': 'application/xml; charset=utf-8' } });
};
