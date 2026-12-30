# Whippet's website

Astro, built to plain files in `dist` and served by a Cloudflare Worker at [whippet.zawalid.com](https://whippet.zawalid.com).

- `npm run dev` to work on it, `npm run build` then `npx astro preview --port 4321` to see the finished site.
- `npm run check:ui`, `check:seo` and `check:a11y` use the finished site at port 4321, or at an address given after `--`.
- Every feature is described once, in `src/data/features.ts`. The home page, the features page and `llms.txt` read it from there.
- `npm run panels` cuts the pictures of the app out of `docs/features`. `npm run og` draws the share image from the built home page.
- When there is a version to download, fill in `release` in `src/data/site.ts`. The download page and the search engine data follow.
