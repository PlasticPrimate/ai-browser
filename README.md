# AI Browser

A minimal Arc-style macOS browser, built on WebKit, for your AI web apps.

## Build & run (no Xcode needed)

```bash
./scripts/build.sh && open "build/AI Browser.app"
```

Drag `build/AI Browser.app` into `/Applications` if you want it in Launchpad / Spotlight.

## Install on another Mac (e.g. MacBook Air)

1. Download the latest `AI-Browser-x.y.z.zip` from [Releases](https://github.com/PlasticPrimate/ai-browser/releases/latest).
2. Unzip and drag **AI Browser** into **Applications**.
3. Open it once. macOS will block it because it isn't notarized. Go to **System Settings → Privacy & Security**, scroll down, click **Open Anyway**, then confirm.

After that it updates itself. Sparkle checks every 6 hours and on launch, downloads new versions in the background, and installs them when you quit. **AI Browser → Check for Updates…** checks right away.

## Shipping an update

On the build machine:

```bash
./scripts/release.sh            # bump patch, build, sign, publish GitHub Release + appcast
./scripts/release.sh 0.2.0      # or an explicit version
```

Updates are signed with an EdDSA key kept at `~/.config/ai-browser/sparkle_ed25519.key` (never committed).
The matching public key is in `Resources/sparkle_public_key.txt` and is embedded in the app. **Back up the private key.** If it's lost, installed copies can't accept new updates, and everyone has to reinstall once.

## Shortcuts

| Keys | Action |
|---|---|
| ⇧⌘0 | Home (subscriptions and usage) |
| ⌘1 – ⌘9 | Switch AI |
| ⌘R / ⇧⌘R | Reload / reload from origin |
| ⌘[ / ⌘] | Back / forward |
| ⇧⌘H | Back to the AI's home page |
| ⌘S | Hide / show sidebar (when hidden, hover the left edge to peek) |
| ⌘T | Add an AI |
| ⌘= / ⌘- / ⌘0 | Zoom |

The highlight style can be switched under **View → Highlight Style**: Gradient Rim (default), Ambient Glow, or Soft Tile.
Right-click a rail icon to edit its color, reload it, or remove it.

## How it works

- `Model/BrowserModel.swift`: sites (saved in UserDefaults), the selected tab, and one `WebTab` per site, created the first time you open it and never torn down.
- `Web/WebTab.swift`: owns the `WKWebView`. It sets up persistent `WKWebsiteDataStore.default()`, a Safari user agent, `inactiveSchedulingPolicy = .none` so background tabs keep streaming, OAuth popups, file uploads, downloads to ~/Downloads, mic/camera access, and JS dialogs.
- `Model/Subscriptions.swift` + `UI/HomeView.swift`: the Home page. Plans are typed in by hand (the AI sites don't expose billing). Usage counts seconds an AI is the visible tab while the app is in front and the Mac had input in the last 5 minutes, per calendar month, in UserDefaults.
- `Web/WebHost.swift`: one rounded AppKit container that holds every web view and only toggles which one is visible.
- `UI/`: the rail, the three highlight treatments, the viewport card, and the add/edit sheet.

## Notes

- The Command Line Tools ship without SwiftUI's macro plugin, so the code uses `@ViewState` (an alias for `SwiftUI.State`) instead of `@State`.
- Sparkle 2.10.1 is downloaded into `Vendor/` by `scripts/fetch_sparkle.sh` and linked directly, without SwiftPM.
- **Code signing (temporary local cert → planned Apple Developer ID):** Builds currently sign with a persistent self-signed certificate (`AI Browser Local Signer`, stored outside the repo in `~/.config/ai-browser/codesign.keychain-db`, with backup `.p12` + `.pass` alongside the Sparkle Ed25519 key). Because every build shares the same certificate identity, macOS remembers Keychain ("Always Allow") and mic/camera permissions across updates. The public half is at `Resources/AI-Browser-Local-Signer.cer`.
- **Upgrading to an Apple Developer ID later:** Once you enroll in the Apple Developer Program and install a `Developer ID Application` certificate in Keychain, `scripts/build.sh` automatically detects and switches to it (with Hardened Runtime + timestamp), or you can pass `CODESIGN_IDENTITY="Developer ID Application: ..."`. Add `xcrun notarytool submit` in `scripts/release.sh` at that point to remove the first-run Gatekeeper warning too.
- Links to other sites open in your default browser, and ⌘-click always does.
- Sign-in popups (Google, Apple, Microsoft, X) open in a small child window.
