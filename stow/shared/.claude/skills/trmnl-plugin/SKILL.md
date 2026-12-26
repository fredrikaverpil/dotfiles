---
name: trmnl-plugin
description: Build or change plugins (recipes) for the TRMNL X e-ink display, served by LaraPaper on rpi5-homelab. Use for anything involving TRMNL, LaraPaper, or its MCP tools.
---

# TRMNL plugin

LaraPaper (`http://rpi5-homelab:4567`) renders plugins, which it calls recipes,
for a TRMNL X. Add what you learn here, tersely.

## Git and LaraPaper

LaraPaper runs its own copies, in its database; nothing syncs them. Git holds
the backup, in `~/.dotfiles/nix/hosts/rpi5-homelab/larapaper/`:

- `<name>/`: the source of each plugin of our own. Change it here first, then
  put it into LaraPaper: `scripts/render` for a whole plugin, MCP
  `patch-recipe-markup` for a small edit.
- `playlists.yml`: the playlists. Change them through MCP, then update the file
  from `list-playlists`. Fredrik also edits them in the web UI, so compare
  first, and keep what is newer there.

Commit after every change. Never commit secrets or the values Fredrik fills in.

## Off limits

The "Week calendar" recipe (id 2) holds secret links. `patch-recipe-markup` is
the only recipe tool allowed on it: its reply holds no links. Every other one
can return them, so never read or render it, and never read LaraPaper's database
or logs. For more than a patch, Fredrik imports a ZIP of the source in the web
UI. Its playlist items are fine to change.

## Workflow

1. Agree on content, layout and data source. Prefer sources without an API key.
2. Write `settings.yml` and `full.liquid` in
   `~/.dotfiles/nix/hosts/rpi5-homelab/larapaper/<name>/`. Use
   `week-calendar/` there as the example. Keep `id` fixed: it is what makes an
   import update the plugin in place.
3. Run `~/.claude/skills/trmnl-plugin/scripts/render <plugin-dir> <out.png>`. It
   imports the plugin into LaraPaper and takes a full-size screenshot. Look at
   it, also with missing data, long text and failed fetches.
4. Add it to a playlist (MCP `list-playlists`, `add-playlist-item`) and update
   `playlists.yml`. Fredrik judges it on the device.
5. Commit the source and `playlists.yml`.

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
- A playlist with a time window wins over one without; an empty one is skipped.
  The windows follow the time zone in the LaraPaper user's settings, else UTC.
- To show the next screen at once: touch bar > Next Screen. Holding both ends of
  the bar opens the Wi-Fi setup instead.
- Docs: [LaraPaper](https://usetrmnl.github.io/larapaper/),
  [TRMNL framework](https://trmnl.com/framework)
