# Alien Pomodoro

A focus timer with a collectible card game living inside it.

Finish a focus session, earn coins, open card packs, and collect 170 alien specimen cards (R / SR / SSR / NBR rarities, plus a 40-card Christmas set), all drawn in black-and-white woodcut style for E Ink. Duplicates turn into shards you can trade for the cards you are missing, three copies of a card fuse into a higher rarity, and you can pin a wish card to bias your pulls. Your favourite specimen can sit on the home screen as a desk pet that grows with your focus time.

Around the game sits the serious part: a Pomodoro timer with jar and tomato-clock skins, a liquid level that rises as you focus, daily check-ins with a 6-egg progress row, weekly tasks, milestones, themed card sets, a specimen cabinet, and an album that tracks what you own. Published on the InkApp store.

## Device and platform

Built for the XTEINK X4 Pro E Ink reader (InkApp devices such as S4 and X4 Classic where supported), written in Lua on the InkApp AI Studio platform. Current version: 1.0.58 (see `project-files/manifest.json`).

## Structure

- `project-files/` — the app source (Lua). Entry point and modules live here; `manifest.json` describes the app.
- `assets/` — icons and artwork in raw and `.xic` runtime form.
- `xtapp-studio/` — Studio project metadata from the export, kept so the project can be re-imported into InkApp AI Studio.

## Status

Maintained by Mark. Exported from InkApp AI Studio for open-source release; the feedback QR asset was removed from this public copy.

## License

MIT
