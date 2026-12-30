# Making a release

Releases are made on a Mac, not on GitHub, so the signing key never leaves it.

1. Set `MARKETING_VERSION` in `App/project.yml`, in both places, and write what changed at the top of `CHANGELOG.md`. Commit.
2. Run `scripts/test.sh`, then `scripts/check.sh` on a fresh build.
3. Run `RELEASE_KEYS=<folder> scripts/release.sh`. It builds, signs, asks Apple to notarize, and packs the disk image. Most of
   the time is waiting for Apple. Everything ends up in `build/release`; nothing is published.
4. Open `build/release/Whippet-X.Y.Z.dmg` and try it.
5. Tag the commit `vX.Y.Z`, push it, and make the GitHub release with both disk images, the `.sha256` file and `notes.md`.
   Never move a tag once it is pushed.
6. Put `build/release/whippet.rb` in the Homebrew tap as `Casks/whippet.rb`. It only works once the release is public.
7. Set `release` in `website/src/data/site.ts`. Then, in `website`: `npm run build`, the three checks against `npm run preview`,
   `npx wrangler deploy` and `npm run indexnow`. Pushing alone does not change the site.

`scripts/dmg/background.html` is the installer window's picture. After a change, run `node scripts/dmg.mjs` in `website`.
