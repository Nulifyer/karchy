A test-only language for `tests/languages.sh` (D-343): a few French
strings, enough to see each part read them, and its `locales.json` entry.
The test puts it in place of karchy's own languages (`default/i18n/<code>/`),
so what it checks stays fixed as those are translated. This folder is never
packaged.
