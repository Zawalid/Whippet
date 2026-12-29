/** Short answers to things people look up. Each starts with what a Mac can already do. */
export interface Guide { slug: string; title: string; description: string; lead: string; parts: { title: string; text: string[]; code?: string; image?: string; alt?: string }[] }

export const guides: Guide[] = [
  {
    slug: 'rename-many-files', title: 'How to rename many files at once on a Mac',
    description: 'Rename a batch of files on a Mac with Finder, or see every new name before anything changes with Whippet. Replace words, number files or add dates.',
    lead: 'Finder can do the simple cases. When you want to see every new name first, use Whippet.',
    parts: [
      { title: 'With Finder', text: ['Select the files, right-click one of them and choose Rename. You can replace text, add text, or give them all a name with a number or a date.', 'The window shows one example name, so check the first few files afterwards. Command-Z in Finder takes it back.'] },
      { title: 'With Whippet', text: ['Go to the folder, mark the files with Shift-Down or Command-click, and press Command-R.', 'Replace words, number them, or add each file’s own date. Every new name is shown over its old one before anything changes, and one Command-Z brings all the old names back until the panel closes.'], image: 'rename-number', alt: 'Six pictures about to be renamed, each new name over the old one' },
    ],
  },
  {
    slug: 'find-text-in-screenshots', title: 'How to find a screenshot by the words in it',
    description: 'You remember what a screenshot said, not what it is called. How to select text in one picture on a Mac, and how to search the words in all your screenshots.',
    lead: 'Screenshots are named after the time you took them, which is the one thing nobody remembers.',
    parts: [
      { title: 'One picture at a time', text: ['Open the picture in Preview and drag over the words. Your Mac recognizes the text, so you can copy it. That helps once you have found the right one.'] },
      { title: 'All of them at once', text: ['Press Option-Space and type at least three letters of what the screenshot said. Files that say it come below the names.', 'Press Command-F to look only at what files say, and choose Pictures at the top. The words are framed in each screenshot.', 'The first reading takes a while, and waits for power or half a battery. What Whippet reads stays on your Mac.'], image: 'inside-screenshots', alt: 'Two screenshots that say late fee, with the words framed' },
    ],
  },
  {
    slug: 'find-uncommitted-git-projects', title: 'How to find projects with uncommitted work',
    description: 'Find every Git project on your Mac with changes you never committed or pushed, with a line in the terminal or by typing git in Whippet.',
    lead: 'Work that was never committed is easy to forget when you have many projects.',
    parts: [
      { title: 'In the terminal', text: ['Run this in the folder that holds your projects. It lists the changed files of each one.'], code: 'for d in */; do [ -d "$d/.git" ] && echo "$d" && git -C "$d" status --short --branch; done' },
      { title: 'With Whippet', text: ['Press Option-Space and type git. Every project with work left to commit or push is listed, with how much.', 'Highlight one for its branch, what changed last and its latest commits. Whippet only reads your projects. “To push” is what your Mac last heard, because nothing is fetched.'], image: 'projects', alt: 'Projects with uncommitted and unpushed work' },
    ],
  },
];
