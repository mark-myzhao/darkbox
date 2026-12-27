# Contributing

Bug reports and pull requests are welcome. For a larger change, please open an issue first.

Write issues, pull requests, commits, code comments and documentation in English. The interface is
in Chinese.

**Never commit or attach personal photos or negatives.** The tests draw their own pictures.

## Web version

Needs Node 22. In `web/`:

```sh
npm ci
npx playwright install chromium   # first time only
npm test                          # builds, then tests
python3 -m http.server -d dist    # preview at http://localhost:8000
```

`web/upstream/` is an unmodified copy of the Claude artifact that Darkbox started as, so don't edit
it. Put new code in `web/app/`, and changes to the upstream page in `web/patches.mjs`.

Merging to `main` publishes the site.

### Update from the artifact

This is done by the maintainer.

1. Copy the changed files into `web/upstream/` and set `web/UPSTREAM_VERSION`.
   Leave out the sample negatives (`f*.jpg`): they are personal photos, and the build refuses them.
2. Run `npm test`. If upstream changed something the shell relies on, the build names the
   patch in `web/patches.mjs` that no longer fits.

## iOS version

Needs a Mac with Xcode. [ios/README.md](ios/README.md) explains how to install it, how the code is
laid out and how to run the tests.

## Pull requests

- Keep each pull request to one change, and prefer the simplest code that is easy to read and maintain.
- Add or update a test when behaviour changes. GitHub runs the tests of the version you touched.
- For a change you can see, add a screenshot without personal photos.

By contributing, you agree that your contribution is licensed under the project's [licence](LICENSE).
Third-party material keeps its own licence: add it to the table in the [README](README.md#licence).
