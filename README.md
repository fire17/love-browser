# Love Browser 0.3.1

Browse with vertical tabs, split views and Peek. Follow a command from the sidebar into WebKit.

[Love Apps](https://github.com/fire17/love-apps) · [Love language and SDK](https://github.com/fire17/Love/tree/love/love)

## Try it

Trace a new-tab command through browser/dispatch.blood. Test with a temporary profile and the local headless fixture.

From this checkout, with the prerequisites below in place, run

```sh
BLOOD_CC="$PWD/clang-sonoma" lovec test browser core --offline
```

Experimental WebKit browser for macOS 14+. Keep personal browsing and imports outside a test session.

Use the [browser guide](Guide.md) for the keyboard commands and [compatibility notes](Arc-Compatibility.md) for migration limits. The WebKit fixture runs on loopback. Supply an absolute LOVE path to the compiler launcher for the build. Run `./build.command` to produce the signed local bundle in the parent folder. Use your own disposable profile. The optional Lens generator starts with an empty trace.

An experimental, locally signed browser for Apple silicon on macOS 14. The executable uses the Love Lens fork of Blood. The window, sidebar, session state, trace recorder and browser controller use Love's current .blood source format. AppKit provides the native controls and WebKit loads websites. The start page, history and trace views use HTML. Native adapters palette.m and files.m present AppKit controls, drag gestures, system panels and WebKit delegate callbacks. Their public entry points are bound in browser/mac.blood. Python runs only for migration and packaging.

## What changed

This is a port of [Angroys/zen-browser-blood at b73caaa](https://github.com/Angroys/zen-browser-blood/tree/b73caaa995af25da28a9aab6723a04065347d88e). The existing WebKit bindings, model, layout, keyboard controls, persistence and tests are adapted from its MPL 2.0 code. The Love-specific command path, inspection, migration, library, Peek and folder changes are in this directory. The browser engine itself is Apple's.

For this Mac the source was selected for first-party Blood code, system WebKit, Apple silicon, vertical tabs and existing split support. [Context](https://github.com/context-dot-dev/blood-browser) prioritizes unattended browsing. [Bloodia](https://github.com/johnafarmer/bloodia-browser) lists macOS 15 for Mac builds. [Artery](https://github.com/VICTOREB13/Artery) targets Windows. No cross-browser speed ranking was assumed.

- browser/dispatch.blood sends every menu and sidebar command through a persistent Love graph. The graph resolves implicit target tabs from focus. Equal commands are separate occurrences. UI effects execute after a bounded drain.
- browser/app.blood owns web views, session saving, navigation and Peek. browser/model.blood stores folders, custom tab names, profile keys and archive entries. Browser state is serialized on the main thread.
- browser/trace.blood records 512 metadata events in a ring. The live inspector uses a separate nonpersistent web view. A zero parent means unknown. Page phases correlate per view, so overlapping or cancelled loads can be ambiguous. Duration measures the named operation or elapsed navigation time, not site CPU.
- Browser actions, navigation start/commit/finish/failure, crashes, unloads, library activity, redraws and session saves have instrumentation. WebKit subprocess internals, individual subresources, headers, page JS, console and bodies are outside this trail. ⌥⌘I opts the current view into WebKit inspection. The trace has no URL or page-title fields. Browsing history and browser sessions necessarily contain private URLs.
- The offline Lens reads a compiler-generated call graph. It associates events with the corresponding handlers and shows source context. Static edges are possible calls. Reviewing recorded metadata does not replay website effects. The export has up to 512 records, ordered by sequence in the viewer.
- Each active profile uses the system default store or a named WebKit store derived from the Arc profile association. Imported history and bookmarks form a local combined library. Opening a library link uses the current tab's store. A tab retains its original store when moved to another space. Explicit --profile directories have in-memory website data and persistent browser session files.

## Build and verify

Use the Love Lens kit generated with [the Love fork](https://github.com/fire17/Love/tree/love) and its matched std-store. Set LOVE to the absolute path of the Love launcher, or have lovec on PATH with its matching BLOOD_STD_STORE. Xcode Command Line Tools, zsh and LLVM 20 are required. Set LOVE_CLANG if Clang is outside Homebrew's llvm@20 directory. The included wrapper retargets the compiler's fixed macOS 15 Clang triple to 14.0. The build checks the Mach-O deployment target and signs the bundle locally. The bundled icon was rendered from Love.svg.

```sh
./build.command
python3 make_lens.py
B="../Love Browser.app/Contents/MacOS/LoveBrowser"
"$B" --smoke
"$B" --benchmark
"$B" --audit
"$B" --verify-library
python3 evidence/verify_headless.py "$B"
python3 evidence/files/check.py
```

For unit tests, run `BLOOD_CC="$PWD/clang-sonoma" "$LOVE" test browser core --offline` from this directory with the kit on disk. The 68 browser checks use temporary data and an internal loopback server. --verify-library reads the destination library and checks rendering and filtering in a new temporary profile without visiting any listed URLs. --audit checks the session without rewriting it.

## Nonactivating tests

Use the test modes described in AGENTS.md. The --background flag requires --profile DIR and cannot be combined with --trace or --private. Use a disposable path. This mode is for observing layout and benchmarking, with activation prohibited and mouse events ignored. Unlike --headless it creates a native window below normal windows. The active user app keeps focus. Normal interactive launches are unchanged.

## Window controls and batch CLI

The [keyboard guide](Guide.md) and [compatibility table](Arc-Compatibility.md) cover macOS actions. Open the normal bundled app, optionally with --commands. Cmd+K searches actions, Cmd+L preselects the current address and Cmd+T defers tab creation until confirmation. Use @ to narrow to tabs or > to narrow to commands. The view is native and its actions rejoin the Love command graph. Recent suggestions are drawn from up to 200 Love visits. Selecting a page suggestion uses the current context. The saved library has a separate search. The search provider receives text submitted as a web query.

Cmd+Shift+N launches --private with a fresh session, temporary website data and no writes to the normal profile. Cmd+Option+N uses the same facility for a smaller floating window. Closing either ends that child process. These windows cannot transfer their authenticated state to the primary process. Quitting the primary process does not terminate other windows. Explicit downloads, print jobs and captures can leave files on disk. No guarantee of forensic erasure is made.

Add archive_after_hours to settings.json for optional archiving. Zero or omission keeps it disabled. A five-minute timer, enabled only when requested, considers unloaded normal tabs with a known activity timestamp. It excludes pinned items, split pairs, home pages and each space's current selection. Background unloading uses unload_after_minutes, default 20. The media/form check is conservative and cannot detect every web app's unsaved state. Use 0 to disable background unloading.

```sh
B="../Love Browser.app/Contents/MacOS/LoveBrowser"
"$B" --headless --jobs 4 --timeout-ms 15000 --text https://example.org https://example.com
"$B" --private --commands
```

The first argument must be --headless. Each HTTP(S) input has a separate hidden WKWebView. The process shares a nonpersistent website data store and has no upload or download panel. It needs macOS WindowServer. Use a new process per independent login context. Concurrency is 1–16, default 4. Each URL has its own timeout in milliseconds (1–300000, default 30000). The optional --hold-ms retains final views briefly for measurement, up to 60000 ms. Without it finished views are dropped on the next iteration. Jobs do not promise fully independent subprocesses.

Standard output is JSON Lines in completion order with an input index starting at zero, ok, HTTP status (zero if unknown), status, elapsed_ms and commit_ms. --text adds the title and up to 65536 UTF-16 code units of visible text captured at navigation completion. Dynamic content may change after that event. This output can contain private text. The executable returns 0 on success, 1 if one or more pages failed, and 2 for invalid arguments or initial setup failure. For routine automation allocate a small queue, restrict destinations to trusted inputs and set a deadline.

## Offline Arc import

Run `python3 import_arc.py` on macOS with Python 3.9 or newer, with the app bundle alongside this folder. It uses the standard library and an explicit allowlist of Arc files. Close Arc before a fresh migration for a consistent SQLite snapshot. A nonempty WAL stops the import. Set --source, --profile or --browser to use other locations. An existing destination is preserved. Test a deliberate new import in an empty separate destination. The importer creates a private staging directory, checks source sizes and modification times, validates the session with the actual browser, then renames the directory into place.

The importer also extracts cached PNG site icons, keyed by a SHA-256 hash of the lowercase hostname. Run `python3 import_arc.py --icons-only` to supplement a previous import. It adds missing files without changing tabs. These images and their host keys are private. No remote favicon service is queried.

The imported files stay under ~/Library/Application Support/Love Browser. Do not distribute this folder. The owner can read the unencrypted JSON, database and captures. The app and source archives exclude the profile.

- session.json contains the sidebar and local history. New visits are limited to the last 1,000 entries and normal closed tabs to 500. The in-memory undo stack holds 25 closed tabs. Clear Local History removes Love visit and archive entries. It keeps original imports, WebKit browsing data and navigation stacks.
- library.json contains the searchable index. visits.sqlite stores the full imported visit and URL rows for the selected fields. Captures holds the PNG copies. Separate JSON files preserve capture, window, shortcut, routing and download-name metadata.
- Nested folder paths become labeled groups. The app retains local files and unsupported schemes as text entries. It does not run transferred scripts, recreate Easel documents from metadata or apply imported routing rules. Authentication tokens, passwords, cookies, site storage, payment data and extensions are excluded. No Arc cloud service is contacted.
- The original data stays in Arc. A single local home tab is added on migration. Imported webpages load on selection.

## Scope

This developer build implements part of the Arc workflows. Desktop accounts, cloud sync, extensions, full profile controls, nested editable folders, routing, live folders, Boosts, AI features and Easel editing remain incomplete or absent. There is no general browser updater, Apple notarization or independent security audit. See [compatibility](Arc-Compatibility.md), the performance report and test details.

## Licenses

The browser files remain available under MPL 2.0, including the modified sources. See LICENSE. The Love graph in core and the Objective-C package in objc are from the local Love fork and its Blood base. See LICENSE-Love, THIRD-PARTY-NOTICES.md and UNICODE-LICENSE.txt. The app uses original branding. No Arc binary or branding assets are bundled.

## For agents

Start with the example above. Read the relevant source and tests before changing anything. Use a scratch directory for generated outputs and report the revision, platform and observed result. Ask before accessing personal data, using paid services or enabling persistent integrations.
