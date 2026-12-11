# AI Browser: rules for agents

**First read the owner's global rules in `~/Vibecoding Rules/AGENTS.md`** (the owner, this machine, keeping docs clean). This file adds what's specific to AI Browser. How it works is in [README.md](README.md).

## Design
- Use the app's own design as the main reference: SettingsView's type, grouped containers, dividers, dots and keycaps.
- Settings sizes are for a small sheet. Full-window pages (like Home) scale them up by about a third (24pt title, 17pt rows, 14pt secondary), or they look tiny.
- Run new screens through Impeccable (impeccable.style) so they don't look AI-made. That means:
  - no Inter
  - no uppercase eyebrow labels, big-number hero blocks or status pills
  - no identical card grids, nested cards, glows, gradient text or greeting headers
  - plain lists, sentence-case headings, and a headline that states the actual state

## Testing
- Follows `~/Vibecoding Rules/AGENTS.md`: run fast deterministic offline checks on synthetic data before releasing, reproduce and lock in real bug fixes with a small permanent regression test, cap retries at 2–3 attempts (no doom loops or repeated benchmark runs), and use offscreen `ImageRenderer` PNG checks for UI control matching.
- The owner tests visual feel and real browsing by hand via Sparkle releases.

## Build and release
- To build: `./scripts/build.sh && open "build/AI Browser.app"`.
- To check a look without screen access, render the view offscreen with `ImageRenderer` (compile all sources except App.swift plus a small main.swift). It can't draw ScrollView, TimelineView or the web views, so render the inner view (e.g. `HomeContent`).
- To release: `./scripts/release.sh`. This publishes a public GitHub release and Sparkle update, so only release when the owner says so in chat.
- Signing keys live in `~/.config/ai-browser/` and never go in the repo, which is public.

## Keeping docs clean
- This file holds lasting rules only, under about 60 lines. Put open work in a `HANDOFF.md` and delete each entry when it's done.
- `.githooks/pre-commit` blocks leaked secrets/build artifacts and warns (non-blocking) on doc budgets and Swift files >800 lines. In a fresh clone, turn it on with `git config core.hooksPath .githooks`.
