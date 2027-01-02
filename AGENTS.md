# Pokemon Draft Connector: guide for agents and developers

The one guide for changing this repo. `CLAUDE.md` only imports it; edit this file. README says what the mod does. `docs/roadmap.md` holds what's approved and next, and ideas awaiting MacLeod (craft:roadmap).

## Purpose
Connects fan games to the draft bot (macbrack/poke-drafter): box and trainer card sync, battle blocking of undrafted
Pokemon, draft marks. Nothing else: no gameplay content. MacLeod owns the project and brings the requests.

## How to work here
MacLeod's standards are the same as in macbrack/rejuvenation-plus's AGENTS.md ("How to work here", steps 1-13, from
his craft plugin): cost check first and last, the long-term solution, search before adding, never break what works
(pin callers with tests first), reproduce bugs with a failing test, finished-product bar, docs in the same change,
an independent check (club) before delivery, decide or ask. Merge your own PR once CI is green and it passed the
club. Never commit a link file (`draft_link*.json`): it holds the link's secret code (and the bot's webhook URL).

## Layout (one owner per concept)
- `core/hook.rb`, `DraftHook`: the one way a hook goes on a game's method (`around`): by alias, reset-safe, prepended
  only where another mod already prepended that method. A class or method missing when the connector loads is skipped; `install` (for the tests) puts on hooks whose stand-ins appeared later.
- `core/http.rb`, `DraftHTTP`: the only network code: a POST to the bot's own address (direct sync, a link file's
  `url`), and the Discord webhook's multipart POST and GET for a link file with only a `webhook`. Net::HTTP where the engine ships Ruby's stdlib (Rejuvenation),
  mkxp-z's HTTPLite otherwise (Tectonic). HTTPLite is only ever given text.
- `core/tracker.rb`, `DraftTracker`: link files, claims (a new link is claimed by the first playthrough saved, `saved`,
  through each game's `SaveHook` in `game.rb`; never on load), the payload, when to post, and where: the bot's
  address its rosters give, signed with the code (`learn`, `deliver`), before the link file's own way.
- `core/roster.rb`, `DraftRoster`: reads and caches the roster bitset; `drafted?`, `in_force?`.
- `core/update.rb`, `DraftUpdate`: a draft's required connector version, read beside the roster (an embed on the
  same message), kept in `draft_update.txt`; tells the player on a quiet overworld and, past the time the bot gives,
  keeps their Pokemon out of battles (`DraftRoster.keeping?`, `battles?`, which every game's `battle.rb` asks).
- `core/install.rb`, `DraftInstall`: updating from the title menu. The offer a roster message carries (an embed beside
  the requirement), kept in `draft_connector.txt`; the release's signed package for this game, fetched from the bot's
  release message and refused unless its signature (`KEY_N`, the `UPDATE_SIGNING_KEY` secret's public half), game,
  version and every file check out; installing it and restarting the game (`relaunch`; it closes instead where the
  game can't start itself, or must be started in Debug mode); the title menu entry (`title_menu`). Each
  game's `install.rb` names its title scene, colours the entry's panel and says what else an update writes
  (`DraftGame.install_files`: Tectonic rebuilds the connector's entry in `Data/PluginScripts.rxdata`, which the game
  runs its plugins from outside Debug mode, or tells the player to start once in Debug mode when it can't;
  `DraftGame.other_updates`: another updater on the same title screen runs before the restart, so both share it. Reborn
  Tools' is `RebornTools.run`; an updater that restarts the game itself sets `$game_restarting` once
  the new copy has started). Packages are built and signed by `tools/build.rb`.
- `core/gifts.rb`, `DraftGifts`: a league's tournaments (poke-drafter's tourgame.py), lines beside the roster signed
  with the link's code (`DraftTracker.signed_line?`): a prize put in the bag once on a quiet overworld, kept by id in
  the save (`@draft_gifts`) and told to the bot as a `gift` event only once a save keeps it (`saved`); the badge count a
  tournament waits at, only ever told. Each game's `DraftGame` has `item_for`, `item_name` and `give_item`. Link battles
  against another player's game are `DraftWatch.linked`, wrapped around what plays them out in each game's
  `watch.rb` (Reborn's `PokeBattle_OnlineBattle#pbStartBattle`, posted as online play's screen, `Connect`, hands the
  party back, since that screen never returns to the map between battles; Tectonic's Cable Club through the base one); the
  party goes out with each Pokemon's set (`DraftTracker.set_of`) for a tournament's team lock-in.
- `core/eggs.rb`, `DraftEggs`: the trainer's egg picks (poke-drafter's egg_pick rule `each`), a line beside the roster
  signed with the link's code (`draft-eggs v1 <hatch|mark> ...`): marks the drafted choices where the player chooses
  an egg, starts on the egg pick, and with `hatch` gives it where the game would roll; kept on disk with its roster
  (`draft_eggs.txt`), as the bot signed it. Each game's `eggs.rb` says what
  its eggs offer and where it chooses (Reborn: AllGen's `PBStuff::MEGG_POOLS`, `mEggPicker`, and the egg's event's
  variable set as the event starts, `Interpreter#setup`).
- `core/limits.rb`, `DraftLimits`: a league's limits on a mod pack's settings (poke-drafter's `/fairplay tools:`; Reborn
  Tools first), a line per pack beside the roster signed with the link's code (`draft-limits v1 <pack> <setting>=<off|most>,...`),
  kept on disk with its roster (`draft_limits.txt`). The pack asks `DraftLimits.for(pack)` and keeps its own settings
  within them while the linked save is played; the connector only carries them and reports the pack's settings in
  force with each post (`watch.tools`, from each game's `DraftGame.pack_settings`), so the bot flags a game that
  doesn't keep to them.
- `core/kills.rb`, `DraftKills`: knockouts in trainer battles, kept on each of the player's Pokemon (`@draft_kills`) and
  sent as its `k`: who gets the blow (the move's user, a status's inflicter, the last hitter for a lingering effect,
  nobody for hazards, weather or a foe's own move), told apart by the animation the engine plays before damage
  between moves; each game's `kills.rb` names those animations and hooks where its statuses are
  inflicted, where a hit's effects run (Rough Skin, Rocky Helmet hitting back) and, in Tectonic, its lasting effects.
- `core/marks.rb`, `DraftMarks`: the per-save Draft Checks choice (Checks, Red X, Both, Hide) and which picture a Pokemon
  gets by it; each game's `marks.rb` decides whose Pokemon are marked and draws them.
- `games/<game>/game.rb`, `DraftGame`: that game's facts (party, boxes, entry, badges, card, other character). Every
  game defines the same methods; core calls nothing else game-specific.
- `games/rebornverse/`: what Reborn and Rejuvenation share (the same engine): most of `DraftGame`, and in `marks.rb`
  who gets a mark and the battle banners. Their own `game.rb` adds only `other_character?`, `player_id` and
  `badge_art`; `watch.rb` holds the engine's fair play hooks; their `marks.rb` draws on their screens and defines `catchable?`.
- `core/watch.rb`, `DraftWatch`: fair play (poke-drafter's game-sync-spec.md section 8): what the game saw, kept as a
  record in the save (`$PokemonGlobal`'s `@draft_watch`) and sent as the post's `watch`, trimmed once a post is
  accepted, and the save's baseline (every Pokemon in detail, the items, money, badges) the first time it sees a
  save. Where each Pokemon came from is stamped as it's made (`PokemonHook`); the debug menu, battles, field moves, saving,
  loading and trades are each game's hooks (`games/<game>/watch.rb`, with the engine's shared ones in
  `games/rebornverse/watch.rb`), which also give the game's difficulty, codes and code packs (`fair_settings`,
  `code_packs`), how its battles share Mega Evolution and Gigantamax (`mega_slots`: Reborn's AllGen option), its file digests (`game_files`) and the baseline's reads (`places`, `mon_detail`, `items`). It
  only reports: the bot judges.
- `games/<game>/battle.rb`, `marks.rb`: that game's battle blocking and marks. Rejuvenation blocks with the engine's
  battle-only `unusable` flag; Reborn and Tectonic have none, so a battle-long mark does it (Reborn: the battle's own
  count, first send-out and switch checks; Tectonic: `Pokemon#able?`).
- `assets/`: pictures every game uses (the check badge and red X); `assets/banner/` the DRAFTED and UNDRAFTED banners of the Rebornverse games'
  databoxes; a game's own go in `games/<game>/Graphics`.
- `tools/build.rb`, `GAMES`: each game's sources in load order, where its script and assets go. A new source file
  must be listed there (`tests/test_build.rb` fails otherwise).

## Rules
1. **Never raise in hot paths.** Players (MacLeod included) keep `$DEBUG` on, where every exception, even a rescued
   one, costs milliseconds. Use `respond_to?` and nil checks. Network code runs only on background threads and
   catches everything, since an exception that escapes a thread stops the game.
2. **Only the player's own Pokemon**: never a partner's, never while playing another character, never a lent team.
   With no drafted Pokemon able to fight, the player loses the battle (MacLeod's rules). A link battle against
   another player's game (Tectonic's Cable Club, Reborn's online battles) blocks nothing: both games must play it out
   the same.
3. **The contract is poke-drafter's `docs/game-sync-spec.md`**: link files, payload v1, the roster bitset. File names
   (`draft_link*.json`, `draft_claims.txt`, `draft_roster.txt`, `draft_address.txt`) and the save field `draft_checks_hidden` are shared
   with older installs: never rename them.
4. Tectonic numbers its Pokemon its own way: send `GameData::Species.get(species).id_number` (never a form's), the
   key and the game's form; the bot maps them and writes the roster in those numbers.
5. Use the base game's method names; check them against its scripts (Rejuvenation: `Scripts/`; Reborn: `Scripts/`, and
   `patch/Mods/` where the AllGen mod replaces whole files such as `Battle.rb`; Tectonic: the
   plugins packed in `Data/PluginScripts.rxdata`). Every hook goes on through `DraftHook.around` (core/hook.rb), never
   a bare `prepend` or `alias`: the games' mods wrap by alias, an alias taken over a prepend recurses forever, and an
   F12 reset runs every script again in the same Ruby (mkxp-z), so a hook must survive being loaded twice.
6. The built script loads after the base mods in Rejuvenation and Reborn (`patch/Mods/zzzz_`, after the Aura pack
   and AllGen's own files). A customised AllGen can add files that sort later (`zzzzz_...`); a later alias wraps the
   connector's hook, but check such files never replace a method the connector hooks outright.

## Commands
Session start: `git config core.hooksPath .githooks` (the pre-push hook runs the check). The check is
`python3 scripts/scoped_check.py` (`python` on Windows; `--full` for everything), which reads `checks.json`; CI runs the
same script on ready PRs. Open PRs as drafts and mark them ready once the local check passes. Never skip a check to save
minutes: run it locally. Pieces: tests `ruby tests/run.rb`; lint `ruby tools/lint.rb`; build `ruby tools/build.rb`.

Versions: a PR that changes what players get adds a `changes/` fragment (`changes/README.md`); never edit versions
(`version.json`, CHANGELOG headings); releases are automatic. The check fails a PR that does either wrong.
