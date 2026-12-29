/**
 * Where you would do the same job in Spotlight and in Raycast. Read again before changing or publishing: other apps move on.
 * Checked on 2026-12-29 against
 * - https://support.apple.com/guide/mac-help/search-with-spotlight-mchlp1008/mac (apps, sums, Space bar for Quick Look)
 * - https://support.apple.com/guide/mac-pro/spotlight-apd10f8d1038/mac (text in images)
 * - https://support.apple.com/guide/mac-help/rename-files-folders-and-disks-on-mac-mchlp1144/mac (Finder renames several)
 * - https://manual.raycast.com/file-search (names by default, Content Search in settings, details panel, Quick Look)
 * - https://manual.raycast.com/screenshots (Search Screenshots) and https://manual.raycast.com/settings (Option-Space)
 * - https://www.raycast.com/theo_daguier/renaming and https://www.raycast.com/Logan-8f/git-batch-tools (extensions)
 */
export const compared = 'December 2026';
export interface Job { job: string; spotlight: string; raycast: string; whippet: string }
export const jobs: Job[] = [
  { job: 'Open apps and do sums', spotlight: 'Yes', raycast: 'Yes, and much more with extensions', whippet: 'No. Only files, folders and projects' },
  { job: 'Find words inside files', spotlight: 'Yes', raycast: 'Once you turn it on in settings', whippet: 'Yes, and marked where they are' },
  { job: 'Find words in screenshots', spotlight: 'Yes', raycast: 'In a command of its own', whippet: 'In the same search, framed in the picture' },
  { job: 'See a file before opening it', spotlight: 'Press Space for Quick Look', raycast: 'Details beside it, Quick Look on request', whippet: 'Always beside the list. Step in, scroll and copy' },
  { job: 'Rename many files', spotlight: 'In Finder', raycast: 'With an extension', whippet: 'Built in, with every new name shown first' },
  { job: 'Find projects with work left', spotlight: 'No', raycast: 'With an extension', whippet: 'Type git' },
  { job: 'Open it', spotlight: 'Command-Space', raycast: 'Option-Space', whippet: 'Option-Space, or any keys you like' },
];
export const alfred = 'On Alfred? Its file buffer gathers files much as the shelf does. Whippet adds a preview that is always there, renaming that shows you every name first, and your Git projects.';
