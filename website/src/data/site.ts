export const site = {
  name: 'Whippet',
  url: 'https://whippet.zawalid.com',
  title: 'Whippet: fetch any file from any app on your Mac',
  description: 'Press Option-Space, type what you remember, and Whippet brings the file, folder or project. Find, preview, rename, share and more, without opening Finder.',
  minimumMacOS: '26',
  updated: '2026-12-30',
};

/** The published version. Until there is one, the download page says so and nothing links to a file. */
export const release: { version: string; download: string; notarized: boolean } | null = { version: '0.1.0', download: 'https://github.com/Zawalid/Whippet/releases/download/v0.1.0/Whippet-0.1.0.dmg', notarized: true };

export const links = { source: 'https://github.com/Zawalid/Whippet', author: 'https://www.zawalid.com', github: 'https://github.com/Zawalid', linkedin: 'https://www.linkedin.com/in/zakan-walid' };
