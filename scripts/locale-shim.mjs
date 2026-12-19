// Personal test helper:
// On a Chinese-locale Windows machine some frontend tests assert English
// aria-labels/labels that CI (ubuntu) sees. Forcing en-US here keeps those
// tests deterministic. Loaded via NODE_OPTIONS=--import file:///.../locale-shim.mjs
const languages = Object.freeze(['en-US']);
try {
  Object.defineProperty(globalThis, 'navigator', {
    configurable: true,
    enumerable: true,
    writable: true,
    value: { language: 'en-US', languages, locale: 'en-US' },
  });
} catch {
  // Ignore: some runtimes may not allow overriding navigator.
}
for (const key of ['LANG', 'LC_ALL', 'LC_MESSAGES']) {
  process.env[key] = 'en_US.UTF-8';
}
