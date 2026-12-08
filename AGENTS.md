# AI Browser: rules for agents

**First read the owner's global rules in `~/.claude/CLAUDE.md`** (the owner, this machine, keeping docs clean). This file adds what's specific to AI Browser. How it works is in [README.md](README.md).

## Design
- Use the app's own design as the main reference: SettingsView's type, grouped containers, dividers, dots and keycaps.
- Run new screens through Impeccable (impeccable.style) so they don't look AI-made. That means:
  - no Inter
  - no uppercase eyebrow labels, big-number hero blocks or status pills
  - no identical card grids, nested cards, glows, gradient text or greeting headers
  - plain lists, sentence-case headings, and a headline that states the actual state

## Build and release
- To build: `./scripts/build.sh && open "build/AI Browser.app"`.
- To release: `./scripts/release.sh`. This publishes a public GitHub release and Sparkle update, so only release when the owner says so in chat.
- Signing keys live in `~/.config/ai-browser/` and never go in the repo, which is public.

## Keeping docs clean
- This file holds lasting rules only, under about 60 lines. Put open work in a `HANDOFF.md` and delete each entry when it's done.
- A warn-only check runs on every commit and flags docs over budget. In a fresh clone, turn it on with `git config core.hooksPath .githooks`.
