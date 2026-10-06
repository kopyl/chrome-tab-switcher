# Tab Finder for Google Chrome

A macOS port of Oleh Kopyl’s Tab Finder for Safari, reusing its Swift/AppKit panel, SwiftUI settings, search scoring, sorting, keyboard navigation, and visual assets.

The default shortcut is **Option+Tab**. It shows tabs from the last focused regular Chrome window, most recently visited first, and selects the previous tab. Tab/Shift+Tab and the arrow keys move the selection; Return switches; Escape cancels. Command+W closes the selected open tab, Command+P toggles the pinned panel, and Command+H/Command+O jump to history/open tabs. Click a row to switch; the original swipe-to-close gesture is preserved. The pin and “Close tabs list when ⌥ is released” setting control whether releasing Option selects the tab.

## First run

1. Open **`build/Tab Finder for Chrome.app`**. You can move it to Applications first. Opening the app registers its native connector with Chrome for your macOS account.
2. In Chrome, visit **`chrome://extensions`** and enable **Developer mode**.
3. Click **Load unpacked** and select this project’s **`extension`** folder. Alternatively, use **Show extension folder** in the app to reveal the bundled copy.
4. Keep the Mac app running; use **Hide Tab Finder for Chrome in Background** on its welcome screen. Press **Option+Tab** in Chrome.

If you loaded the extension before opening the app, click **Reconnect** in the extension popup. The popup should report “Connected to the Mac app.” Chrome extensions are per profile: repeat **Load unpacked** in every Chrome profile where you want the shortcut, using the same `extension` folder (one copy per profile). If you move the app later, reopen it and reconnect the extension so Chrome learns the new connector path.

The default development build uses ad-hoc signing and the current machine's architecture. The distribution script below produces a Developer ID–signed, notarized universal app for Apple Silicon and Intel. The app targets macOS 12+, and the extension requires Chrome 121+.

## Why there are two parts

Chrome’s [Commands API does not support Tab as a shortcut key](https://developer.chrome.com/docs/extensions/reference/api/commands#supported_keys). A webpage-based overlay would also fail on internal browser pages. Keeping the native panel preserves the original UI and lets Option+Tab work in Chrome’s address bar, new tabs, settings, loading pages, and full-screen windows.

The Manifest V3 extension uses Chrome’s tab APIs and [native messaging](https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging) to communicate with a small bundled Swift host. The companion app retains the existing KeyboardShortcuts library. No webpage content scripts, Accessibility access, or AppleScript automation are needed.

## Chrome data model

- Open tabs use **Chrome tab IDs**, independent of the tab’s `index`. Reordering or dragging a tab does not change its identity. Commands resolve its current window before focusing it.
- MRU timestamps and the focused window live in **`chrome.storage.session`**. They survive service-worker suspension. After a browser restart, Chrome’s `lastAccessed` seeds ordering; obsolete tab IDs are discarded.
- Visited pages live in **IndexedDB**, keyed by URL, with title and last-visited time. This replaces the shared Core Data store. Like the original app, the History section includes previously visited pages whose URLs are not among the displayed open tabs; choosing one opens a new tab. There is no fixed record-count limit, and `unlimitedStorage` supports a growing archive. It starts tracking when installed; it does not import pre-existing Safari or Chrome history.
- Each Chrome profile has its own extension install, extension storage, and native-host connection. A profile without the extension loaded is invisible to the app; pressing the shortcut there shows the most recently focused *connected* profile or nothing. The app chooses the most recently focused connection when opening the panel, then keeps commands on that connection while the panel is open.
- Incognito is disabled explicitly; private tabs are excluded from snapshots, commands, and persistence.
- The host exchanges atomic snapshots and short-lived command/result files under `~/Library/Application Support/Tab Finder Chrome/Bridge`. Connection folders use mode 0700, files use 0600, and the host removes its connection folder when Chrome disconnects. The app ignores snapshots from dead host processes. No local network server is used in the product.
- App appearance and shortcut preferences use the separate `com.kopyl.tab-finder-chrome` preferences domain. The original Safari project and settings are independent.

The original favicon loader is retained: it requests icons from DuckDuckGo, with Google as a fallback. Tab titles and page history stay local; favicon requests include the site hostname.

## Build and develop

Install Xcode with its macOS SDK, then run from this directory:

```sh
./scripts/build.sh
```

The script builds both Swift executables, compiles the original asset catalog, bundles the Chrome extension and dependency resources, and signs the app locally. Open `Package.swift` in Xcode to edit the native code. Launch the packaged `.app` for its assets, resource bundles, and application metadata.

`Vendor/KeyboardShortcuts` is the same 2.3.0 revision used by the Safari project (`045cf174010beb335fa1d2567d18c057b8787165`). Its MIT license is retained. A small change in `Utilities.swift` locates localized resources in the packaged app’s `Contents/Resources`. Building needs no dependency downloads.

The manifest contains a stable **public development key**, so the unpacked extension ID stays `pfelobdlccianchkmjihhobfganeinjk` when moved. The matching ID is in `Resources/ExtensionID.txt`; update both when preparing a Chrome Web Store release. A public key is not a signing secret. Chrome Web Store distribution is a separate release task.

## Sign and notarize for sharing

Run from the project directory:

```sh
./sign.sh
```

This follows `camdic/sign.sh`, using `Developer ID Application: Oleh Kopyl (9QNMAN8CT6)` and the existing `notary` Keychain profile. It checks notarization access before building. Only a genuinely missing profile triggers credential setup: `notarytool` reads the Apple ID and hidden app-specific password directly from the controlling terminal. No password is saved in the script. For unattended runs, configure the profile in Terminal first with `xcrun notarytool store-credentials notary --team-id 9QNMAN8CT6`.

Account, network, and Keychain-access failures are reported without replacing saved credentials. If Apple returns HTTP 403 stating a required agreement is missing or expired, the Account Holder needs to review pending agreements at [Apple Developer Account](https://developer.apple.com/account/) before rerunning `./sign.sh`.

The script builds **both arm64 and x86_64** versions of the app and native messaging helper, combines them into universal binaries, signs the helper before the app with hardened runtime and timestamps, verifies signatures and release entitlements, submits to Apple, checks for `Accepted`, staples and validates the ticket, and requires Gatekeeper assessment to pass.

The final shareable archive is **`~/Downloads/Tab Finder for Chrome.zip`**. It is created only after the release checks pass; a failed run preserves an existing archive. Submission results and failure logs are kept under `build/notarization/run.*`. The extension is included inside the app; your friend still needs to load it in Chrome using **Show extension folder** and the first-run instructions above.

Optional environment overrides are `TEAM_ID`, `IDENTITY`, `NOTARY_PROFILE`, `APPLE_ID`, and `ZIP`. For example:

```sh
ZIP="$PWD/dist/Tab Finder for Chrome.zip" ./sign.sh
```

For a universal development build without submitting to Apple, use `./scripts/build.sh --universal`. Running the development build replaces the app bundle with an ad-hoc-signed build; run `./sign.sh` again before sharing a new release.

## Verification

```sh
npm test
swift test --disable-sandbox --cache-path .build/cache --config-path .build/config --security-path .build/security
python3 tests/native_host.py
```

The JavaScript tests cover stable IDs, ordering, privacy exclusions, loading/internal pages, cross-window activation, closing, reopening, and stale/error cases. Swift tests validate message framing, Unicode, truncated messages, and size limits. The Python integration test runs the real host and checks partial pipe reads, snapshots, commands, responses, file permissions, and cleanup. It uses only Python’s standard library.

For the optional real-browser integration test, install Puppeteer as a development dependency and use Chrome for Testing (regular Chrome may disable extension-loading flags):

```sh
npm install --no-save puppeteer
CHROME_TEST_BINARY='/path/to/Google Chrome for Testing' node tests/browser.mjs
```

It uses an isolated temporary profile and local test pages, exercises the real native messaging connection, and checks MRU, reordered tabs, closing/reopening, internal pages, window focus, and worker-restart persistence. It removes its temporary profile afterward.

The app also has a brief UI smoke mode that renders sample tabs and checks empty-result handling without registering the connector:

```sh
TAB_FINDER_SCREENSHOT="$PWD/build/panel-preview.png" \
  'build/Tab Finder for Chrome.app/Contents/MacOS/TabFinderChrome' --smoke-test
```

## Troubleshooting and removal

If the extension cannot connect, open the packaged app again and click Reconnect. The native-host registration is at `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/com.kopyl.tab_finder_chrome.json`; its `path` must point to the existing app’s `Contents/MacOS/TabFinderChromeHost`. Chrome profiles under the standard Chrome user-data directory share this registration while keeping page histories separate. Custom Chrome user-data directories need a matching host manifest in their own `NativeMessagingHosts` directory.

Removing the extension deletes its IndexedDB history and extension settings for that profile. To remove the companion entirely, quit it, remove the app, and remove its named host manifest and `Tab Finder Chrome` application-support folder. The Safari version has different files and identifiers.
