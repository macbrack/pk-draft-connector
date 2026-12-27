# Pokemon Draft Connector

Connects a Pokemon fan game to the draft bot ([macbrack/poke-drafter](https://github.com/macbrack/poke-drafter)), and
does nothing else: no new Pokemon, items or battle changes. It works on its own or next to other mods, such as the
Aura pack ([macbrack/rejuvenation-plus](https://github.com/macbrack/rejuvenation-plus)).

| Feature | What the player sees |
|---|---|
| Box sync | The party, PC boxes and trainer card (badges, ID, money, Pokedex, play time, sprite, whether you have beaten the Champion, and your death tally: party wipes, battles reset or quit in, and wild encounters reset), how many trainer Pokemon each of your Pokemon has knocked out, which are shiny, your party's nicknames, HP and status (for the bot's stream overlay), every Pokemon's set (held item, moves, ability, nature, IVs, EVs), and the TMs, HMs and move tutors you have (and, in Reborn and Rejuvenation, whether the relearner teaches egg moves yet), so the bot can tell what each Pokemon can learn now, reach the bot's `/caught` and Trainer info whenever they change, a few seconds after the change settles. Offline play is fine; it catches up later. |
| Battle blocking | Pokemon whose family the player didn't draft can't be sent out ("...isn't responding!"). With no drafted Pokemon able to fight, the battle is lost. Only the player's own Pokemon count: never a partner's or a lent team. Link and online battles with a friend's game block nothing. |
| Draft marks | By default a gold check on the player's drafted Pokemon and a red X on the ones they can't use, in the PC and summary, and a banner on wild Pokemon they can catch (Rejuvenation and Reborn: DRAFTED or UNDRAFTED; Tectonic: the check or red X after the level). Each save can pick Both (the default), Checks (only the gold checks and DRAFTED), Red X (only the red X's and UNDRAFTED) or Hide (no PC or summary marks; battles keep DRAFTED). Rejuvenation: the PC box menu's "Draft Marks"; Reborn: Options, "Draft Checks"; Tectonic: Options, User Interface Options, "Draft Checks". |
| Updating in the game | Every game: when the draft bot has a newer connector, the title screen shows "Update Draft Connector", just above New Game. Choosing it downloads the update from the bot, checks it really is this project's release, puts it in place and restarts the game on the new version. Where the game can't start itself (JoiPlay, the Linux and Mac builds, or a Tectonic update that needs one start with `Debug Game.bat`) it closes instead; start it again. It needs a game link (the bot's `/gamelink`). |
| Updates | When a draft requires the newest connector (the bot's `/fairplay require_update:`), a game on an older one says so on the overworld as soon as it learns of the new release, each time the game starts and after every battle. An hour after the release the player's own Pokemon can't battle until they install it (`/connector` in Discord gets it). Nothing outside battle changes. |
| Fair play | For prized leagues: the bot's admins see what the game saw, flagged in their own channel (`/fairplay` in the bot). The debug menu and what it made or changed (Pokemon, money, badges, items), Pokemon from nowhere or duplicated, debug mode, the game's difficulty (Reborn: the AllGen mod's Battle Mode and the Battle Style, Shift or Set) and codes (and the first battle after they change), each battle in which the player took Shift's free switch (Reborn, and Rejuvenation, which offers it whatever its Battle Style option says), every trainer battle with the difficulty it was fought on (so a league can see play off its hard mode), every gym, Elite Four and Champion win (and Reborn's Glass Workstation gauntlet) with the team that won it (each Pokemon's HP and status as the battle ended, for the bot's #progress posts), the difficulty it was won on and any free switches taken in it, the badges the player had at each report, play and saves made without the connector, a save changed outside the game, trades with other players, undrafted Pokemon taken into a battle, field moves (Cut, Surf, Strength, Fly...) used without the HM (or Reborn's TMX) or the badge they need, whoever knows the move (Reborn and Rejuvenation), and mod files or game scripts the league hasn't approved. Trades with the game's own characters, gifts, eggs and evolutions are the game's own and never flagged. Nothing is blocked or changed; it catches casual cheating, not someone who edits the mod. |
| Tournaments | For a league's tournaments (`/tournament` in the bot): a podium trainer's prize goes in their bag by itself, once, and the bot hears of it once a save keeps it (a game without that item says so, and the trainer picks another). The party is sent with who each Pokemon is and its set (held item, moves, ability, nature, IVs, EVs), so a tournament can lock teams in. Link battles against another player's game (Reborn's online battles, Tectonic's Cable Club) are reported with both teams' ids, so the bot can offer a match's result for the players to confirm. A tournament that starts at a badge count reminds the player to wait for it before the next gym; it never stops a battle. Only from lines the bot signs with the link's code. |
| Drafted eggs | Reborn, with the AllGen mod: in the "Choose your Egg" list the `choosemegg` code shows for an abandoned or gifted egg (Onyx, Jasper's Mystery Egg, the Slums, Malchous Forest, Chrysolia), the Pokemon the player drafted get the gold check (where Draft Checks shows gold checks: Both, the default, or Checks) and the list starts on their egg pick. Where the draft says so (the bot's `/fairplay drafted_eggs:`), an egg the game would roll at random hatches the player's egg pick instead; the egg's own event still makes it, offline too once the game has read the egg picks. Needs the bot to send egg picks (drafter 1.54 or newer) and a link the bot can read. |
| Draft limits on Reborn Tools | Reborn: a league can limit the settings of [Reborn Tools](https://github.com/macbrack/pk-reborn-tools) (the bot's `/fairplay tools:`: a mod kept off, the candy and EV amounts kept at most so much). The connector carries the draft's limits to the game, signed by the bot, and keeps them for offline play; Reborn Tools (1.18 or newer) keeps its settings within them while the draft's save is played. Every report says Reborn Tools' settings in force, so the bot flags a game that doesn't keep to them (an older or edited Reborn Tools). |

Nothing happens until the game folder has a link file from the bot, so the mod is safe to keep installed.

## Games

| Game | Status | Install |
|---|---|---|
| Pokemon Rejuvenation | Everything above | Download `draft-connector-rejuvenation.zip` from the [latest release](https://github.com/macbrack/pk-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `patch/Mods/zzzz_draft_connector.rb` and `patch/Graphics/Pictures/Draft/`. |
| Pokemon Reborn | Everything above (Episode 19.5, with or without the AllGen mod) | Download `draft-connector-reborn.zip` from the [latest release](https://github.com/macbrack/pk-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `patch/Mods/zzzz_draft_connector.rb` and `patch/Graphics/Pictures/Draft/`. |
| Pokemon Tectonic | Everything above | Download `draft-connector-tectonic.zip` from the [latest release](https://github.com/macbrack/pk-draft-connector/releases/latest) and unzip it into the game folder (next to `Game.exe`). It adds `Plugins/Draft Connector/` and `Graphics/Pictures/Draft/`. Then start the game once with `Debug Game.bat`, which builds the game's plugins; after that `Game.exe` loads it too. |
| Pokemon Unbound | Planned (an mGBA script and a small companion app) | |

Then, in Discord, run the bot's `/gamelink` and save the file it sends into the same game folder. Load your draft
save and save the game once: the playthrough you save first claims the link. Loading other saves to look through
them does nothing, and other playthroughs in the folder send nothing, even when saved. A new `/gamelink` replaces the
old file and waits for a save again.

**Updating**: choose "Update Draft Connector" on the title screen (it shows while a newer one is out); Tectonic needs
no `Debug Game.bat` for it, since the updater rebuilds the connector's entry in the game's compiled plugins. Otherwise
unzip the new release over the old one (`/connector` in the bot's Discord hands out the newest; in Tectonic, then
start once with `Debug Game.bat` again). Connectors without the title screen updater (Rejuvenation and Reborn 1.15
and older, Tectonic 1.21 and older) are updated by hand once. **With the Aura pack** (releases after 1.6.0) install
both, the pack first; Aura 1.6.0 and older have their own copy of the draft code, so update Aura first. Updating
Aura sets the old `patch` folder aside, so unzip the connector again after it.

## Developing

The sync code is written once and shared: `core/` holds what every Essentials game uses (link files and claims, the
payload, the network client, the roster), and `games/<game>/` holds that game's facts (`DraftGame`), its battle hook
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
  "Run workflow" on it releases whatever is waiting. Each release also carries a signed update package per game
  (`draft-connector-<game>.update`) for the title screen updater, signed with the `UPDATE_SIGNING_KEY` Actions secret
  (an RSA private key, made on MacLeod's PC and never anywhere else; its public half is `KEY_N` in `core/install.rb`,
  and the release stops before tagging if the secret isn't that key: `ruby tools/build.rb --check-key`). A new key
  means a new `KEY_N`, and games on the old one then update by hand once.

Agents and contributors: read [AGENTS.md](AGENTS.md) first.
