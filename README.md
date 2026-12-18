# Pokemon Draft Connector

Connects a Pokemon fan game to the draft bot ([macbrack/poke-drafter](https://github.com/macbrack/poke-drafter)), and
does nothing else: no new Pokemon, items or battle changes. It works on its own or next to other mods, such as the
Aura pack ([macbrack/rejuvenation-plus](https://github.com/macbrack/rejuvenation-plus)).

| Feature | What the player sees |
|---|---|
| Box sync | The party, PC boxes and trainer card (badges, ID, money, Pokedex, play time, sprite) reach the bot's `/caught` and Trainer info whenever they change, a few seconds after the change settles. Offline play is fine; it catches up later. |
| Battle blocking | Pokemon whose family the player didn't draft can't be sent out ("...isn't responding!"). With no drafted Pokemon able to fight, the battle is lost. Only the player's own Pokemon count: never a partner's or a lent team. Link and online battles with a friend's game block nothing. |
| Draft marks | A gold check on drafted Pokemon in the PC and summary, and a mark on wild Pokemon the player can catch whose family is drafted (Rejuvenation and Reborn: a DRAFTED banner; Tectonic: the gold check after the level). Each save picks Checks, Red X, Both or Hide (Rejuvenation: the PC box menu's "Draft Marks"; Reborn: Options, "Draft Checks"; Tectonic: Options, User Interface Options, "Draft Checks"). Red X marks the other way round: a red X on the player's Pokemon they can't use, and an UNDRAFTED banner (Tectonic: the red X) on catchable wild Pokemon whose family isn't drafted. Both shows the checks and the red X's together. Hide takes the PC and summary marks away. |

Nothing happens until the game folder has a link file from the bot, so the mod is safe to keep installed.

## Games

| Game | Status | Install |
|---|---|---|
| Pokemon Rejuvenation | Everything above | Download `draft-connector-rejuvenation.zip` from the [latest release](https://github.com/macbrack/pokemon-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `patch/Mods/zzzz_draft_connector.rb` and `patch/Graphics/Pictures/Draft/`. |
| Pokemon Reborn | Everything above (Episode 19.5, with or without the AllGen mod) | Download `draft-connector-reborn.zip` from the [latest release](https://github.com/macbrack/pokemon-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `patch/Mods/zzzz_draft_connector.rb` and `patch/Graphics/Pictures/Draft/`. |
| Pokemon Tectonic | Everything above | Download `draft-connector-tectonic.zip` from the [latest release](https://github.com/macbrack/pokemon-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `Plugins/Draft Connector/` and `Graphics/Pictures/Draft/`. Then start the game once with `Debug Game.bat`, which builds the game's plugins; after that `Game.exe` loads it too. |
| Pokemon Unbound | Planned (an mGBA script and a small companion app) | |

Then, in Discord, run the bot's `/gamelink` and save the file it sends into the same game folder. The first save
loaded after that claims the link; other saves in the folder send nothing. A new `/gamelink` replaces the old file.

**Updating** is unzipping the new release over the old one (in Tectonic, then starting once with `Debug Game.bat` again). **With the Aura pack** (releases after 1.6.0) install
both, the pack first; Aura 1.6.0 and older have their own copy of the draft code, so update Aura first. Updating
Aura sets the old `patch` folder aside, so unzip the connector again after it.

## Developing

The sync code is written once and shared: `core/` holds what every Essentials game uses (link files and claims, the
payload, the webhook client, the roster), and `games/<game>/` holds that game's facts (`DraftGame`), its battle hook
and its marks; `games/rebornverse/` holds what Reborn and Rejuvenation share, as they run the same engine. `assets/` holds the pictures every game uses. `tools/build.rb` joins them into one script per game. The contract with the bot is poke-drafter's
`docs/game-sync-spec.md`.

- Check: `python3 scripts/scoped_check.py` (`--full` for everything; `python` on Windows) runs lint and tests for what
  the branch changed. Turn the pre-push hook on once per clone: `git config core.hooksPath .githooks`. CI runs the same
  script on ready PRs.
- Tests: `ruby tests/run.rb` (each file alone: `ruby tests/test_<name>.rb`)
- Lint: `ruby tools/lint.rb`
- Build: `ruby tools/build.rb` writes `dist/<game>/`, laid out like the game folder.
- Release: a PR that changes what players get adds a fragment in `changes/` ([changes/README.md](changes/README.md));
  it never edits a version. When fragments reach `main`, the `release` workflow picks the version, writes
  `version.json` and the `CHANGELOG.md` section, runs the full check, tags `vX.Y.Z` and publishes one zip per game.
  "Run workflow" on it releases whatever is waiting.

Agents and contributors: read [AGENTS.md](AGENTS.md) first.
