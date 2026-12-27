# Darkbox 暗盒

Load a roll of film and shoot it, or give digital photos a film look. Darkbox can also turn
photographed colour negatives into positives, add film borders, and export the result as a
photo or as a video of it developing. The interface is in Chinese.

**Open it:** https://mark-myzhao.github.io/darkbox/

Pictures are processed and stored on your own device. Nothing is uploaded.

## Install on an iPhone

Open the link in Safari, tap Share, then Add to Home Screen. From then on it also works
offline. The home-screen app and the Safari page keep separate photos, so install it before
you start using it.

## Layout

| Path | What it is |
| --- | --- |
| `web/upstream/` | Unmodified copy of the original Claude artifact. Never edit it here. |
| `web/app/` | The web shell: saving, memory use, sharing, offline cache, icons. |
| `web/patches.mjs` | Every change the build makes to the upstream page. |
| `web/build.mjs` | Combines the above into `web/dist/`. |
| `web/test/` | End-to-end tests, using generated pictures. |
| `ios/` | Native iOS version, see [its README](ios/README.md). |

## Develop

Needs Node 22. In `web/`:

```sh
npm ci
npx playwright install chromium   # first time only
npm test                          # builds, then tests
python3 -m http.server -d dist    # preview at http://localhost:8000
```

Merging to `main` publishes the site.

## Update from the artifact

1. Copy the changed files into `web/upstream/` and set `web/UPSTREAM_VERSION`.
   Leave out the sample negatives (`f*.jpg`): they are personal photos, and the build refuses them.
2. Run `npm test`. If upstream changed something the shell relies on, the build names the
   patch in `web/patches.mjs` that no longer fits.

## Licence

Darkbox's own code and documentation are under the [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE).
It grants MIT-style rights, commercial use included, to everyone except Anthropic, its affiliates
and those acting for them. Because it excludes a party, it is a source-available licence, not an
[OSI-approved](https://opensource.org/osd) open source one.

These parts belong to others and keep their own licences:

| Part | Where | Licence |
| --- | --- | --- |
| Film data, adapted for this project from [spektrafilm](https://github.com/andreavolpato/spektrafilm) by Andrea Volpato | `web/upstream/luts/`, `ios/Darkbox/Resources/Films/` | CC BY-SA 4.0. Keep `SPEKTRAFILM_LICENSE.txt` and `CHANGELOG.txt` (what was changed) with it. |
| Michroma and Silkscreen fonts | `web/upstream/*.woff2` | SIL Open Font License 1.1, texts in `web/licenses/` |
| Bricolage Grotesque, Michroma, Silkscreen and ZCOOL QingKe HuangYou fonts | `ios/Darkbox/Resources/Fonts/` | SIL Open Font License 1.1, texts next to the fonts |

Film and paper names belong to their manufacturers, who have no connection with Darkbox.
