# Changelog

## 1.35.0 - 2027-01-02
- Reborn: the connector tells the draft bot whether AllGen's Split Mega/Gmax option is on, so Recommend knows a Gigantamax leaves your Mega free.

## 1.34.3 - 2026-12-31
- Breeding a big batch of eggs with Reborn Tools' Incubator no longer makes fair play report "older reports were lost". Pokemon you catch, are given, hatch or breed aren't listed in fair play reports any more, since nothing ever flagged them, so a batch can't push out the reports that matter.

## 1.34.2 - 2026-12-30
- Fair play now sees whether Reborn Tools' Candy Sell Value is Scaled or Zero (Reborn Tools 1.32 or newer), so a draft that requires one can check it.

## 1.34.1 - 2026-12-30
- Reborn: a tournament battle played through Online Play reaches the draft bot as soon as it ends, not only once you leave Online Play, so closing the game from the Online Play screen afterwards no longer loses it.

## 1.34.0 - 2026-12-30
- Your boxed Pokemon now reach the bot with their held item, moves, ability and nature, like your party's, so team advice can count the moves each one knows.
- The bot also hears which TMs, HMs and move tutors you have, and whether the relearner teaches egg moves yet, so it can tell what each Pokemon could learn right now.
- Boxed Pokemon are read in detail only when a sync goes out, and only again once they change, so the regular check on your game costs about what it did before.

## 1.33.0 - 2026-12-27
- Reborn: a league can now limit Reborn Tools' settings (a mod kept off, the candy and EV amounts kept at most so much). The connector carries the draft's limits to the game, keeps them for offline play, and reports the settings in force so the league's admins see a game that doesn't keep to them.

## 1.32.0 - 2026-12-27
- Reborn: in the "Choose your Egg" list (the choosemegg code), the Pokemon you drafted get the gold check and the list starts on your egg pick.
- Reborn: where your draft turns it on (the bot's `/fairplay drafted_eggs:`), an egg the game would pick at random hatches the Pokemon you drafted from it.

## 1.31.0 - 2026-12-27
- Sends each PC box's name and size and where each boxed Pokemon sits, so the draft bot's Box stream widget shows your boxes as they are in the game.

## 1.30.0 - 2026-12-27
- Your party's nicknames, HP and status now go to the draft bot with each sync, so the bot's stream overlay can show your team as it stands.

## 1.29.0 - 2026-12-26
- Fair play's field move check now goes by the HM (or Reborn's TMX) and the badge a move needs, whoever knows the move: using Cut, Surf, Fly and the rest without the HM or the badge is reported with what's missing, and using them with both is never reported, debug mode or not. Fly, Surf and the rest used from the party screen count too.

## 1.28.0 - 2026-12-25
- A gym win now tells the draft bot how each Pokemon came out of the battle (HP left, its status, or fainted), so the #progress post can show it.

## 1.27.0 - 2026-12-24
- Tournament prizes go straight into your bag: when you win a podium place in a league's tournament and pick your item, your game puts it in your bag by itself, once. Save to keep it.
- Your party is now sent with each Pokemon's held item, moves, ability, nature, IVs and EVs, so a tournament can lock your team in.
- Online battles in Reborn and Cable Club battles in Tectonic are reported to the draft bot, so a tournament match's result can be confirmed with a press.
- A tournament that starts at a badge count reminds you to wait for it before taking on the next Gym. It never stops a battle.

## 1.26.0 - 2026-12-24
- Fair play now tells a league's admins when a field move (Cut, Surf, Strength, Rock Smash, Waterfall, Dive, Rock Climb, Magma Drift, or Fly and the others through Smart Travel) is used with no Pokemon that knows it and no golden item, as debug mode allows, in Reborn and Rejuvenation. Once a move a map each time the game is started.
- After "Update Draft Connector" the game now restarts itself on the new version, so you no longer start it again by hand. Where it can't (JoiPlay, the Linux and Mac builds), it closes as before.
- Reborn: when you update the Draft Connector and Reborn Tools has an update waiting too, you're asked about that one first, so one restart covers both.

## 1.25.0 - 2026-12-23
- Your shinies show in your draft boxes: the sync now says which of your Pokemon are shiny, and the bot draws them in their shiny colours.

## 1.24.0 - 2026-12-23
- Your Pokemon's knockouts are counted: every trainer Pokemon one of yours knocks out goes to it (poison, burn and other statuses go to whoever gave them; hazards, weather and a foe's own recoil count for nobody) and reaches the bot with your boxes, which can show each Pokemon's count.

## 1.23.0 - 2026-12-23
- Games linked through Discord move to the draft bot's own address by themselves, and follow the bot if it moves again (to its own website): nobody has to run `/gamelink` again. While the address can't be reached, the game keeps syncing the way it did.

## 1.22.0 - 2026-12-22
- Games sync straight with the draft bot instead of through Discord, once you run `/gamelink` again and put the new file in your game folder: your boxes, roster, update notices and title screen updates all come from the bot itself. Older link files keep working through Discord as before.
- Rejuvenation: taking the free switch as the foe sends in its next Pokemon is reported to fair play, as in Reborn (the game offers it whatever its Battle Style option says).
- Every game: an important win says how many free switches were taken in that battle.
- Tectonic: "Update Draft Connector" on the title screen installs a newer connector from the draft bot, as in Rejuvenation and Reborn. No `Debug Game.bat` run is needed afterwards: the update rebuilds the connector in the game's compiled plugins too.
- Tectonic: opening the party or the PC reads your draft roster at once, so a pick or trade made a moment ago shows straight away.
- Tectonic fair play: the game's own scripts no longer look different between players on different connector versions.
- The connector now lives at github.com/macbrack/pk-draft-connector, which its files name as their source.
- Reborn: the Glass Workstation gauntlet (the two masked fights and Shelly and Cain) is reported as an important win, with your team.
- In a draft that drafts regional forms on their own, the other family's form can no longer battle and gets the red X: with the Pichu family, Alolan Raichu is kept out; with the Alolan Raichu family, Raichu is. Pokemon both families share, such as Pichu and Pikachu, still battle for either.

## 1.21.0 - 2026-12-21
- A trade with another player now reports both Pokemon in full (personal ID, original trainer, IVs and EVs, and where each came from in your save), so the draft bot can check that what you got really came from your partner's linked save.
- The save's first snapshot and an unconfirmed roster's Pokemon list now include each Pokemon's personal ID and original trainer.

## 1.20.1 - 2026-12-20
- Rejuvenation and Reborn: the title menu's "Update Draft Connector" entry shows in red when a connector update is available, as each game shows its own important updates.

## 1.20.0 - 2026-12-20
- Fair play: the game now tells the draft bot which roster it is using, and once that roster has gone half an hour without being confirmed with Discord, the Pokemon it lets battle in full detail, so admins can see exactly what differs from the draft.

## 1.19.0 - 2026-12-20
- The death tally now counts resets in wild encounters (Wild resets) apart from resets in trainer battles (Battle resets), so shiny hunting doesn't count as running from a fight. Your existing count stays under Battle resets.

## 1.18.1 - 2026-12-19
- The message telling you to update the Pokémon Draft Connector (and why your Pokémon can't battle until you do) now shows in red, so it stands out from the game's own text.

## 1.18.0 - 2026-12-19
- The trainer card now keeps a death tally: how many times your whole party was knocked out, and how many times you reset or quit in the middle of a battle. It's kept beside the game, so loading an older save doesn't wipe it.

## 1.17.0 - 2026-12-19
- Fair play: every trainer battle is reported with the difficulty it was fought on and whether it was won, so a league can see each fight played off its hard mode (Boo League 9: AllGen). These go with the next save, not as posts of their own.

## 1.16.0 - 2026-12-19
- Rejuvenation and Reborn: update the connector from the title screen. When the draft bot has a newer one, choose
  "Update Draft Connector" (just above New Game); the game downloads it, checks it's a real release, installs it and
  closes, and starts on the new version next time. This version is installed by hand once; every update after it
  comes from the title screen.
- The reminder to update now says where: the title screen while it offers the update, else `/connector` in Discord.
- Rejuvenation and Reborn: picks and trades reach the game faster. It checks the draft every minute instead of every five, and at once when you open the party or PC.
- Switching between saves that have draft links no longer carries over when the last roster was confirmed with Discord, so fair play judges each save on its own.

## 1.15.1 - 2026-12-19
- Links made before the update keep working: the game signs its link claims itself, so nobody has to save or link again.

## 1.15.0 - 2026-12-19
- The files the game keeps beside its link files (the roster, the required update and which save claimed a link) are now signed, so a hand-edited copy is ignored. After this update, save the game once so it claims the link again.
- Fair play: the game now tells the bot which roster it is playing on, so a draft roster file edited by hand can be spotted by the league admins.

## 1.14.2 - 2026-12-19
- Draft marks show right away: a linked save loaded from the title screen has them from the first moment, and a save that has just linked to the draft reads its roster as it saves, so there is no short wait with no checks or X marks.

## 1.14.1 - 2026-12-19
- A save that was already linked to one draft now moves to a newer link from another draft (a new test draft, say) the next time you save, instead of staying on the old link and syncing nowhere. Another player's link in the same draft is still never taken.

## 1.14.0 - 2026-12-19
- The game now tells the draft bot as soon as it launches with your save, instead of a few seconds into play.
- A new link file nobody has saved through yet is announced in game, once per launch, telling you to save the game to finish linking.

## 1.13.2 - 2026-12-19
- Rejuvenation: wild battles no longer crash as they start (since 1.6).
- Reborn: after an F12 reset, the summary's moves pages and the Options screen no longer crash with "stack level too deep", and Draft Checks stays in Options.
- After an F12 reset the game keeps its draft link, so syncing and battle checks carry on without saving first.
- A damaged roster file on disk no longer switches the draft's battle checks off; the connector reads past it.

## 1.13.1 - 2026-12-18
- Reborn: fixed the "stack level too deep" crash when opening the Options screen with AllGen's Split Mega and Gigantamax mod installed.

## 1.13.0 - 2026-12-18
- Reborn fair play: each battle where you took the Shift style's free switch (changing Pokemon as the foe sends in its next one) is reported, with how many. A switch on your own turn isn't one.

## 1.12.0 - 2026-12-18
- When your draft requires the newest connector, the game tells you as soon as a new one is out, and an hour later your Pokémon can't battle until you install it. `/connector` in Discord gets it.

## 1.11.0 - 2026-12-18
- Fair play: the debug menu's report now says what it changed: the money (before and after), badges, and each item added or taken.
- Fair play: if the watch ever stops on an error, every later post says so, so admins know it saw nothing more that session.
- Fair play: reports go out at once instead of on the next overworld check: every save and the debug menu are sent as they happen, and anything else an admin should hear of (a Pokemon edited in the debug screen, too) as soon as the player is back on the map, without the usual wait.
- Fair play: taking one of your own undrafted Pokemon into a battle is reported (each Pokemon once a session), with the opponent.

## 1.10.0 - 2026-12-18
- Reborn: the Battle Style option (Shift or Set) is reported with the Battle Mode, as in "AnyGo (Set)", so a switch between free switching and Set is tracked like a change of difficulty.

## 1.9.0 - 2026-12-18
- Fair play: every gym, Elite Four and Champion win is reported with the team that won it and the difficulty it was won on, and every report says how many badges the player had then.
- Reborn: the AllGen mod's Battle Mode (Reborn, AllGen or AnyGo, in Options) is reported as the game's difficulty, and each switch is reported.

## 1.8.1 - 2026-12-18
- Fair play: when more than 50 things wait to be reported, the rest go out in the next post instead of waiting for something new to happen.
- Fair play: a failure while reading the game's files can no longer stop the game.

## 1.8.0 - 2026-12-18
- For league admins: the first time the connector sees a save, it sends a full snapshot of it (every Pokemon with its level, nature, ability, item, moves, IVs, EVs and stats; the bag and PC items; money, badges and play time), so a game linked partway through shows what was there before.

## 1.7.0 - 2026-12-18
- The game tells the draft bot when the player last saved (and at what play time), so league admins can see it in the bot's `/gamelinks`.

## 1.6.0 - 2026-12-18
- Fair play for leagues: the game now tells the draft bot what it saw, for the league's admins (`/fairplay` in the bot): the debug menu and Pokemon made or edited in it, Pokemon from nowhere or duplicated, debug mode, the difficulty and codes and the first battle after they change, play and saves made without the connector, a save changed outside the game, trades with other players, and which mod files and game scripts are installed. It changes nothing in the game and blocks nothing; trades with the game's own characters, gifts, eggs and evolutions are never flagged.

## 1.5.0 - 2026-12-18
- Your trainer card now tells the draft bot once you've beaten the Champion, so your Trainer info can show it.

## 1.4.0 - 2026-12-18
- A new `/gamelink` now links the first playthrough you save, not the first one you load: load your draft save and save once. Looking through your other saves no longer takes the link.

## 1.3.1 - 2026-12-18
- Draft marks now show Both by default: gold checks on your drafted Pokémon and red X's on the ones you can't use, with DRAFTED and UNDRAFTED banners on catchable wild Pokémon. Pick Checks in Draft Checks (Rejuvenation: the PC box menu's Draft Marks) for the old look.

## 1.3.0 - 2026-12-18
- Draft Checks has a new choice, Red X: instead of gold checks on your drafted Pokémon, the ones you can't use get a red X in the PC and summary, and catchable wild Pokémon you didn't draft get an UNDRAFTED banner (Tectonic: a red X after the level). A Both choice shows checks and red X's together. Checks stay the default. In Rejuvenation it's the PC box menu's Draft Marks command.

## 1.2.0 - 2026-12-11
- Pokemon Reborn (Episode 19.5, with or without AllGen): box and trainer card sync, battle blocking of undrafted Pokemon and draft marks. Unzip `draft-connector-reborn.zip` into Reborn's folder (next to `Game.exe`). Turn the gold checks off in Options, Draft Checks. Online battles block nothing.

## 1.1.1 - 2026-11-28
- Release notes now say how to install or update each game's zip.

## 1.1.0 - 2026-11-23
Unzip `draft-connector-tectonic.zip` into Tectonic's folder (next to `Game.exe`), then start once with `Debug Game.bat`.

- Pokemon Tectonic: box and trainer card sync, battle blocking of undrafted Pokemon and draft marks. Turn the gold checks off in Options, User Interface Options, Draft Checks. Cable Club link battles block nothing.

## 1.0.0 - 2026-11-23
Unzip `draft-connector-rejuvenation.zip` into Rejuvenation's folder (next to `Game.exe`).

- Pokemon Rejuvenation: box and trainer card sync, battle blocking and draft marks, moved here from the Aura pack
  (rejuvenation-plus) so they work without it. Existing link files, claims and saves carry over unchanged.
