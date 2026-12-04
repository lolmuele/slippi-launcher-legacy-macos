// Added by slippi-launcher-legacy-macos.
//
// Electron 26 ships Chromium 116 and Node 18.16. Upstream targets Electron 34
// (Chromium 132, Node 20), so the Launcher or its dependencies may call
// JavaScript built-ins that don't exist here yet (Object.groupBy,
// Promise.withResolvers, Set methods, iterator helpers, ...). Babel/esbuild
// only lower syntax, not missing functions, so polyfill the ECMAScript
// standard library. Web APIs (URL, fetch, ...) are deliberately left alone.
import "core-js/es";
