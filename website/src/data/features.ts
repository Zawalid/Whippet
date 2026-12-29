/** Every feature. The home page, the features page and llms.txt are all built from this, so it only says what the app really does. */
export interface Feature {
  id: string;
  title: string;
  /** Its name in the list on the home page. */
  short: string;
  text: string;
  keys?: string;
  /** A picture in src/assets/panels, and what it shows. */
  image: string;
  alt: string;
}
export interface Group { id: string; title: string; intro: string; features: Feature[] }

export const groups: Group[] = [
  {
    id: 'find', title: 'Find anything', intro: 'From any app, by whatever you remember about it.',
    features: [
      { id: 'open', title: 'Open it from any app', short: 'open from any app', keys: '⌥␣', image: 'start', alt: 'The start screen, with pinned folders, what just arrived and what was opened last', text: 'Your pinned folders, what just arrived and what you opened last are already there. Press it again and it is gone. It reopens where you left it.' },
      { id: 'search', title: 'Search by name', short: 'search by name', image: 'search', alt: 'Results for har, with the project Harbor first and its details beside it', text: 'Type a few letters. What you use most comes first, with where it is beside it.' },
      { id: 'inside', title: 'Search inside files', short: 'search inside files', keys: '⌘F', image: 'inside', alt: 'Files that say late fee, one of them a screenshot', text: 'From three letters on, files that say what you type come below the names. It reads text, code, PDF and Office files.' },
      { id: 'screenshots', title: 'Find words in screenshots', short: 'find words in screenshots', image: 'inside-screenshots', alt: 'Two screenshots that say late fee, with the words framed', text: 'It reads the words in your screenshots too, and frames them in each one.' },
      { id: 'places', title: 'Jump between the places that say it', short: 'jump between matches', keys: '⌘G', image: 'inside-only', alt: 'Only files that say late fee, with the words marked in the preview', text: 'Look only at what files say, and go from one place in the file to the next.' },
      { id: 'kinds', title: 'Narrow it to a kind', short: 'filter by kind', image: 'search-kinds', alt: 'The list of types: folders, pictures, documents, code and films', text: 'Keep only folders, pictures, documents, code or films, or what changed today or this week.' },
      { id: 'words', title: 'Or type the kind', short: 'type .pdf or today', image: 'search-words', alt: 'PDF files with harbour in their name', text: 'An ending such as .pdf, or a word such as today, yesterday, week, image or folder, beside anything else you type.' },
      { id: 'path', title: 'Type a path', short: 'type a path', keys: '⌘L', image: 'path', alt: 'A path being completed as it is typed', text: 'Paths complete as you type, and pasted ones work.' },
      { id: 'browse', title: 'Walk through folders', short: 'walk through folders', image: 'browse', alt: 'The Documents folder on the left and the highlighted file on the right', text: 'Return goes in, Backspace goes up. The list is on the left, and what is in the highlighted item is on the right.' },
      { id: 'keyboard', title: 'The wrong keyboard still works', short: 'forgive the wrong keyboard', image: 'keyboard', alt: 'The folder Work, found by typing it with an Arabic keyboard turned on', text: 'A name typed with another keyboard turned on is found all the same. Here, work typed on an Arabic keyboard.' },
      { id: 'no-dead-ends', title: 'No dead ends', short: 'offer a way on', image: 'empty-search', alt: 'Nothing found, with suggestions for what to try', text: 'When there is nothing to list, the panel says why and offers what to do about it.' },
    ],
  },
  {
    id: 'see', title: 'See it first', intro: 'Whatever is highlighted is already open beside the list.',
    features: [
      { id: 'pdf', title: 'PDF pages', short: 'read PDF files', image: 'preview-pdf', alt: 'A rental contract, page 1 of 3', text: 'Page by page. Press the right arrow to step in, scroll and copy.' },
      { id: 'code', title: 'Code', short: 'preview code', image: 'preview-code', alt: 'A Swift file with colors and line numbers', text: 'With colors and line numbers.' },
      { id: 'markdown', title: 'Markdown', short: 'show Markdown as a page', image: 'preview-markdown', alt: 'Notes about a flat, shown as a page', text: 'As the page it is meant to be.' },
      { id: 'pictures', title: 'Pictures and films', short: 'show pictures and films', keys: '⇧⌘Y', image: 'preview-picture', alt: 'A drawn landscape with its size and date', text: 'With their size and date. Films play right there, and Quick Look opens anything large.' },
      { id: 'zip', title: 'ZIP files', short: 'look inside ZIP files', image: 'preview-zip', alt: 'The folders in a ZIP file', text: 'What is in them, without unpacking.' },
      { id: 'grid', title: 'Folders of pictures become a grid', short: 'turn folders into picture grids', keys: '⌘1', image: 'grid', alt: 'A folder of pictures as a grid, with one shown large', text: 'By itself, when a folder is mostly pictures. Each folder remembers how you like it.' },
      { id: 'wide', title: 'Pictures across the whole panel', short: 'fill the panel with pictures', keys: '⌘Y', image: 'grid-wide', alt: 'Pictures across the whole panel', text: 'Hide the preview and the pictures get all the room. Command-plus and Command-minus change their size.' },
    ],
  },
  {
    id: 'do', title: 'Do it right there', intro: 'Everything you would have opened Finder for, and a good deal it cannot do.',
    features: [
      { id: 'actions', title: 'Every action in one place', short: 'every action in one list', keys: '⌘K', image: 'actions', alt: 'The list of actions for a file', text: 'Open with, show in Finder, copy the path, pin, move, rename, move to Trash and more. Type to find one.' },
      { id: 'mark', title: 'Mark several', short: 'act on many at once', keys: '⇧↓', image: 'marked', alt: 'Four files marked', text: 'Opening, sharing, renaming and dragging are then for all of them.' },
      { id: 'rename', title: 'Rename many at once', short: 'rename many files', keys: '⌘R', image: 'rename-number', alt: 'Six pictures about to be renamed, each new name over the old one', text: 'Replace words, number them, or add each one’s date. Every new name is shown before anything changes.' },
      { id: 'undo', title: 'Undo', short: 'undo it', keys: '⌘Z', image: 'undo', alt: 'Six renamed pictures, with Undo', text: 'Renames, moves and Move to Trash can be undone until the panel closes. Nothing is ever written over.' },
      { id: 'shelf', title: 'Gather files on the shelf', short: 'gather files on a shelf', keys: '⌘B', image: 'shelf', alt: 'Three files from different folders on the shelf', text: 'Pick files up in different folders, then move, copy, share or drag them together. They stay until you take them off.' },
      { id: 'bring', title: 'Bring the shelf along', short: 'bring them all here', image: 'shelf-bring', alt: 'Moving the three files of the shelf to the Desktop', text: 'Go to any folder and move or copy everything on the shelf there.' },
      { id: 'move', title: 'Move and copy', short: 'move and copy', keys: '⌘M', image: 'move', alt: 'Moving two files to Documents', text: 'Type where to, and they are there.' },
      { id: 'share', title: 'Share', short: 'send by AirDrop', keys: '⇧⌘S', image: 'share', alt: 'AirDrop, Mail and Messages for an invoice', text: 'AirDrop, Mail, Messages, or anything else your Mac offers.' },
      { id: 'smaller', title: 'Make pictures smaller', short: 'make pictures smaller', image: 'make-smaller', alt: 'Three sizes for two pictures, with what they will weigh', text: 'It says what they will weigh before you choose. The originals stay as they are.' },
      { id: 'convert', title: 'Convert pictures', short: 'convert pictures', image: 'make-convert', alt: 'Converting a picture to PNG, HEIC or PDF', text: 'To JPEG, PNG, HEIC or PDF, with the size of each beside it.' },
      { id: 'join', title: 'Join PDF files', short: 'join PDF files', image: 'make-pdf', alt: 'Two PDF files about to be joined', text: 'In the order you choose. ZIP files are made and unpacked from the same list.' },
      { id: 'paste', title: 'Paste as a file', short: 'paste text as a file', keys: '⇧⌘V', image: 'paste', alt: 'Copied text that became a file, with its name ready to change', text: 'Copied text, a picture or a link becomes a file, named after its first words.' },
      { id: 'new', title: 'Make a new file', short: 'make a new file', image: 'new-file', alt: 'Whippet offering to create notes.md', text: 'Type new notes.md in any folder. Type new alone for a list, with your own templates.' },
    ],
  },
  {
    id: 'projects', title: 'Know your projects', intro: 'For anyone with a folder of Git projects.',
    features: [
      { id: 'unfinished', title: 'What is left to commit or push', short: 'list unfinished projects', image: 'projects', alt: 'Projects with uncommitted and unpushed work', text: 'Type git anywhere for every project with work left in it.' },
      { id: 'home', title: 'A home for each project', short: 'overview a project', keys: '⌘I', image: 'project-home', alt: 'The branch, last changes, scripts and commits of a project', text: 'Its branch, what changed last, its scripts and its latest commits, as soon as you highlight it.' },
      { id: 'front', title: 'The project you are working in', short: 'start where you are working', keys: '⌘J', image: 'front', alt: 'Opened over Warp, with the two projects open there first', text: 'Over a terminal or an editor, the projects open there come first. Works with Warp, Visual Studio Code, Cursor, Windsurf and Zed.' },
      { id: 'changes', title: 'What changed, line by line', short: 'show changed lines', keys: '⌘G', image: 'changes', alt: 'The changed lines of a file', text: 'The lines that changed since the last commit are in the preview. One key switches to the whole file.' },
      { id: 'history', title: 'The history of a project', short: 'browse commits', keys: '⌘T', image: 'history', alt: 'The commits of a project', text: 'Every commit of a project or a folder, and the files in it.' },
      { id: 'versions', title: 'Every version of a file', short: 'open old versions', image: 'history-file', alt: 'The versions of a file and what each one changed', text: 'What each one changed, what is different since, and the whole file as it was. Open an old version or save a copy.' },
      { id: 'scripts', title: 'Run its scripts', short: 'run project scripts', keys: '⌘E', image: 'scripts', alt: 'The scripts of a project, with the line each one runs', text: 'From package.json, composer.json, Makefile and script files, each with the exact line that will run, in a new Warp tab.' },
      { id: 'asks', title: 'Asks before anything risky', short: 'ask before a deploy', image: 'scripts-asks', alt: 'Asking once more before running deploy', text: 'What may send something out, or lose something, asks once more.' },
      { id: 'own-words', title: 'Your own words', short: 'type your own commands', image: 'commands', alt: 'Running claude in a folder', text: 'Inside a folder, type warp, code or claude to open it there or run a command. Add your own in settings.' },
    ],
  },
  {
    id: 'space', title: 'Find the space', intro: 'What fills your disk, and what you can get back.',
    features: [
      { id: 'largest', title: 'The largest first', short: 'see what takes up space', keys: '⌘S', image: 'space', alt: 'Folders by size, and what the largest is made of', text: 'Folders and files with the largest first, and what each folder is made of. Copies that share their room count once.' },
      { id: 'builds', title: 'What builds left behind', short: 'find old build folders', image: 'space-builds', alt: 'Build folders, with the command that makes them again', text: 'Build folders in one list, each with the command that makes it again.' },
    ],
  },
  {
    id: 'fit', title: 'Make it yours', intro: 'It stays out of the way until you want it.',
    features: [
      { id: 'panel', title: 'A panel that fits', short: 'keep the panel open', keys: '⌘P', image: 'panel-menu', alt: 'The menu of the panel', text: 'Drag it anywhere, resize it at any edge, and keep it open when you need it to stay.' },
      { id: 'small', title: 'Small when you want it', short: 'shrink to a list', keys: '⌘Y', image: 'small', alt: 'The panel without its preview', text: 'Without the preview it is just the list.' },
      { id: 'light', title: 'Light and dark', short: 'light and dark', image: 'browse-light', alt: 'The panel in light mode', text: 'It follows your Mac.' },
      { id: 'menubar', title: 'In the menu bar', short: 'live in the menu bar', image: 'menubar', alt: 'The menu bar panel, with the folder of the front Finder window', text: 'The folder of your Finder window, ready to open in Warp or copy as a path, and what you opened last.' },
      { id: 'settings', title: 'Shortcuts for anything', short: 'shortcuts for any folder', image: 'settings', alt: 'Settings, with shortcuts and what is searched', text: 'Give any folder or command its own shortcut. Choose what is searched, and what is left out.' },
    ],
  },
];

export const all = groups.flatMap((group) => group.features);
export const feature = (id: string): Feature => {
  const found = all.find((f) => f.id === id);
  if (!found) throw new Error(`There is no feature called ${id}`);
  return found;
};
