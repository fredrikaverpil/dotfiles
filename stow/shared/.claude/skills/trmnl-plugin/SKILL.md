---
name: trmnl-plugin
description: Build or change plugins (recipes) for the TRMNL X e-ink display, served by LaraPaper on rpi5-homelab. Use for anything involving TRMNL, LaraPaper, or its MCP tools.
---

# TRMNL plugin

LaraPaper (`http://rpi5-homelab:4567`) renders plugins, which it calls recipes,
for a TRMNL X. Add what you learn here, tersely.

## Off limits

The "Week calendar" recipe (id 2) holds secret links. Never read, render or
update it through MCP, and never read LaraPaper's database or logs. Change its
source only; Fredrik imports the ZIP in the web UI.

## Workflow

1. Agree on content, layout and data source. Prefer sources without an API key.
2. Write `settings.yml` and `full.liquid` in
   `~/.dotfiles/nix/hosts/rpi5-homelab/larapaper/<name>/`. Use
   `week-calendar/` there as the example. Keep `id` fixed: it is what makes an
   import update the plugin in place.
3. Run `~/.claude/skills/trmnl-plugin/scripts/render <plugin-dir> <out.png>`. It
   imports the plugin into LaraPaper and takes a full-size screenshot. Look at
   it, also with missing data, long text and failed fetches.
4. Add it to the playlist (MCP `list-playlists`, `add-playlist-item`). Fredrik
   judges it on the device.
5. Commit the source.

## Secrets

The dotfiles repo is public. API keys go in a `password` field, the only type
MCP masks, and Fredrik fills them in through the web UI.

## Facts

- Screen: 1872×1404, 16 greys. TRMNL's framework scales by 1.8 itself, so CSS
  sizes are for about 1040×780.
- Font: Inter, set as `'Inter Variable', 'Noto Sans', sans-serif` (plain `Inter`
  does not resolve). It loads from trmnl.com; Noto Sans is installed, as are
  Noto Serif, Noto Sans Mono and Open Sans (also Condensed). Google Fonts load
  through a `<link>`.
- `refresh_interval` is in minutes. The image is redrawn when it is up, even if
  the data did not change.
- Liquid's `date` prints UTC. Convert times to the user's zone explicitly.
- One polled URL arrives as `data` itself, several as `data.IDX_0`,
  `data.IDX_1`, ...
- Among several URLs, a JSON list arrives as `data.IDX_n.data`, an empty one as
  `data.IDX_n`; a failed fetch as `data.IDX_n.error`.
- `polling_headers` in `settings.yml` is `Name=value`, joined by `&`.
- An uncaught script error leaves the screen blank. Use a `select` field where a
  typo would cause one.
- To show the next screen at once: touch bar > Next Screen. Holding both ends of
  the bar opens the Wi-Fi setup instead.
- Docs: [LaraPaper](https://usetrmnl.github.io/larapaper/),
  [TRMNL framework](https://trmnl.com/framework)
