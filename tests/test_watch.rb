# Fair play (core/watch.rb with the Rebornverse engine's hooks, games/rebornverse/watch.rb, and Reborn's codes and
# online trades): what it reports, against stand-ins for the game's own classes (Scripts/Pokemon.rb, Debug.rb,
# Save.rb, Load.rb, Trading.rb, Online/Trade.rb, Battle.rb). Honest play must report nothing an admin would act on.
class Scene_Trade   # Online/Trade.rb: the hook goes on only where the game has online trades
  def initialize(user, index, theirs) @username, @index, @theirchosen = user, index, theirs end
  def execute_trade
    $Trainer.party[@index - 1] = @theirchosen
  end
end
require_relative 'support/reborn'
require 'json'

W = DraftWatch
$t = 3600
DraftGame.define_singleton_method(:play_time) { $t }

# Scripts/Pokemon.rb: every Pokemon the game makes goes through new; a copy through clone or Marshal.
class PokeBattle_Pokemon
  attr_accessor :species, :dexnum, :form, :level, :personalID, :exp, :iv, :ev, :moves, :item, :trainerID, :eggsteps,
                :hp, :totalhp, :status
  def initialize(species, level, player = nil, withMoves = true, form = 0)
    @species, @level, @form, @dexnum = species, level, form, { BULBASAUR: 1, RATTATA: 19, NINJASK: 291, SHEDINJA: 292, MEW: 151 }[species] || 0
    @personalID, @exp, @iv, @ev, @moves, @item, @trainerID, @eggsteps = rand(2**32), level**3, [10] * 6, [0] * 6, [], nil, 111, 0
    @hp = @totalhp = level * 3
  end
  def isEgg?; @eggsteps > 0; end
end
DraftHook.install
Mon = PokeBattle_Pokemon
Box = Struct.new(:pokemon)
Trainer = Struct.new(:name, :id, :party, :money, :badges) { def numbadges; 0; end }
$Trainer = Trainer.new('Aby', 111, [Mon.new(:BULBASAUR, 10)], 500, [])
Storage = Struct.new(:boxes)
Global = Struct.new(:daycare, :challenge, :pokemonSelectionOriginalParty, :pcItemStorage)
GameSystem = Struct.new(:save_count)
$PokemonStorage = Storage.new([Box.new([Mon.new(:RATTATA, 4), nil])])
$PokemonGlobal = Global.new([[nil, 0], [nil, 0]])
$game_switches = {}
$game_system = GameSystem.new(4)
GAMEVERSION = '19.5.0'

# Scripts/Reborn/RebornScripts.rb: codes by name, each a switch; several names can share one.
PASSWORD_HASH = { 'doublemoney' => :Moneybags, 'moneybags' => :Moneybags, 'qolcode' => 2001, 'debug' => :MiniDebug_Pass }
# Its packs: each turns on its codes one by one; a code the game doesn't have is left out.
BULK_PASSWORDS = { 'qol' => %w[qolcode doublemoney gone], 'nothing' => %w[gone] }

# Scripts/Debug.rb: the debug menu picks a command from its CommandList; the debug screen edits one Pokemon.
class CommandList
  def initialize(keys) @keys = keys end
  def getCommand(index) @keys[index] end
end
DraftHook.install
# Its Set Money and Add Item commands (Debug.rb's setmoney, additem) change the money and the bag.
def pbDebugMenu(pick = 1)
  cmd = CommandList.new(%w[warp addpokemon setmoney additem]).getCommand(pick)
  $Trainer.party << Mon.new(:MEW, 50) if cmd == 'addpokemon'
  $Trainer.money = 999_999 if cmd == 'setmoney'
  $bag_counts[:RARECANDY] = 99 if cmd == 'additem'
end
DraftHook.install
# Reborn's EV/IV screen (AllGen's patch/Mods/Debug.rb) sets one value in place: pkmn.ev[stat] = n.
def pbPokemonDebug(origin, pkmn, pkmnid = nil, selected = nil, heldpoke = nil)
  return pkmn.ev[1] = 252 if $ev_edit
  pkmn.iv = [31] * 6
  $Trainer.party << Marshal.load(Marshal.dump(pkmn)) if $duplicate   # the debug screen's Duplicate
end
DraftHook.install
# Scripts/Save.rb and Load.rb.
$saves = []
def saveNew
  $game_system.save_count += 1
  $saves << Marshal.dump([$Trainer, $PokemonStorage, $PokemonGlobal, $game_system.save_count])
  true
end
DraftHook.install
def checkConversions; end
DraftHook.install
def load_save(data)
  $Trainer, $PokemonStorage, $PokemonGlobal, $game_system.save_count = Marshal.load(data)
  checkConversions
end
# Scripts/Trading.rb: an in-game character's trade makes the Pokemon they give.
def pbStartTrade(pokemonIndex, newpoke, nickname, trainerName, online = false, newLevel = nil, trainerID = nil)
  $Trainer.party[pokemonIndex] = Mon.new(newpoke, newLevel || 10)
end
DraftHook.install
# Battle.rb.
class PokeBattle_Battle
  def initialize(opponent, party2, online = false, outcome = 1)
    @opponent, @party2, @online, @outcome = opponent, party2, online, outcome
  end
  def isOnline?; @online; end
  def pbStartBattle(canlose = false)
    yield self if block_given?   # what happens during the battle
    @decision = @outcome    # 1 won, 2 lost
  end
  attr_accessor :shiftStyle   # Field.rb: ($Settings.battlestyle == 0)
  # pbSwitch's offer of a free switch (Shift style) and a forced replacement both pick through pbSwitchPlayer; a
  # switch on the player's turn isn't lax.
  def pbSwitchPlayer(index, lax, cancancel) $pick end
end
DraftHook.install
Foe = Struct.new(:name, :title) { def fullname; "#{title || 'Gym Leader'} #{name}"; end }

# The tracker's post-now (core/tracker.rb), counted: the debug menu and screen ask for one as they close.
$posts_now = 0
DraftTracker.define_singleton_method(:now) { $posts_now += 1 }

LINK = { 'trainer' => 'Aby', 'code' => 'c0de' }
look = -> { W.look(LINK, DraftGame.held) }
# every trainer battle is a 'fight' (checked on its own below); the rest of these checks read the other events
fight = ->(e) { e['k'] == 'fight' }
events = -> { W.ledger['events'].reject(&fight) }
kinds = -> { events.().map { |e| e['k'] } }
taken = []   # the fights the last take accepted
take = lambda do
  out = W.ledger['events'].dup
  W.acked(out.length, [], W.ledger)
  look.()
  taken.replace(out.select(&fight))
  out.reject(&fight)
end

# ---- the first look ----
$Trainer.party[0].iv = [1, 2, 3, 4, 5, 6]   # HP, Atk, Def, SpA, SpD, Spe, as calcStats reads them
# the bag lists each item once in its pocket and counts it (pbQuantity); the PC's store keeps [item, count]
$bag_counts = { POTION: 3, REPEL: 0, TM01: 1 }
$PokemonBag = Struct.new(:pockets).new([nil, %i[POTION REPEL RARECANDY], [], [:TM01]])
$PokemonBag.define_singleton_method(:pbQuantity) { |item| $bag_counts[item].to_i }
PCItems = Struct.new(:items)
$PokemonGlobal.pcItemStorage = PCItems.new([[:REVIVE, 2]])
look.()
base = W.ledger['baseline']
party, boxed = base['mons']
check("the first look takes the save's baseline: play time, money, badges, every Pokemon where it's kept",
      base['t'] == 3600 && base['money'] == 500 && base['badges'].zero? && base['mons'].length == 2 &&
      party['at'] == 'Party' && party['s'] == 'BULBASAUR' && party['l'] == 10 && boxed['at'] == 'Box 1' &&
      boxed['s'] == 'RATTATA', base.inspect)
check("each Pokemon in detail, IVs and EVs sent as HP, Atk, Def, SpA, SpD, Spe",
      party['iv'] == [1, 2, 3, 4, 5, 6] && party['ev'] == [0] * 6 && party['egg'] == false && party['moves'] == [],
      party.inspect)
check("and the items: the bag's (none it has run out of) and the PC's",
      base['items'] == { 'Bag' => [['POTION', 3], ['TM01', 1]], 'PC' => [['REVIVE', 2]] }, base['items'].inspect)
check("the post carries it", W.payload[0]['baseline'] == base && W.payload[2].include?('baseline'))
W.acked(0, %w[baseline], W.ledger)
look.()
check("until a post carrying it is accepted: then it's gone from the save", !W.ledger.key?('baseline') &&
      !W.payload[0].key?('baseline'))
first = take.()
check("the first linked look takes what the save holds as known, and says so",
      first.map { |e| e['k'] } == ['start'] && first[0]['mons'] == 2 && first[0]['t'] == 3600)
look.()
check("honest play with nothing new reports nothing", events.().empty?)

# ---- Pokemon from nowhere ----
W.urgent?   # what came before is done with
caught = Mon.new(:RATTATA, 5)
$Trainer.party << caught
look.()
e = take.()
check("a Pokemon made in play (caught, gifted, hatched, bred) is play's own: no event, as nobody judges it",
      e.empty?, e.inspect)
check("and nothing urgent", !W.urgent?)
check("but it's known, so a second copy of it would show", W.ledger['known'][caught.personalID] == 1)

# Reborn Tools' Incubator Tools breed up to 300 Day Care eggs at once, straight into the PC (zzzz_incubator_utilities.rb):
# an event each pushed out everything waiting past the newest 200 ("older reports were lost", Boo League 9, 2026-12-30)
$PokemonStorage.boxes << Box.new(Array.new(300) { Mon.new(:BULBASAUR, 1).tap { |m| m.eggsteps = 5120 } })
look.()
check("a box of 300 bred eggs notes nothing and loses nothing", W.ledger['events'].empty? && W.ledger['dropped'].zero?,
      [W.ledger['events'].length, W.ledger['dropped']].inspect)
$PokemonStorage.boxes.pop


pbDebugMenu
check("closing the debug menu posts at once", $posts_now == 1)
check("and what it noted is urgent, once", W.urgent? && !W.urgent?)
look.()
e = take.()
check("the debug menu is reported as opened, with the command chosen",
      e.select { |x| x['k'] == 'debug_menu' }.map { |x| x['c'] } == %w[open addpokemon], e.inspect)
check("and a Pokemon it made is new, from the debug menu",
      e.any? { |x| x['k'] == 'new' && x['o'] == 'debug' && x['s'] == 'MEW' })
check("a menu that changed no money, badges or items notes no changes", e.none? { |x| x['c'] == 'changes' }, e.inspect)

pbDebugMenu(2)
pbDebugMenu(3)
look.()
e = take.()
changes = e.select { |x| x['c'] == 'changes' }
check("what the debug menu changed is noted as it closes: the money as before and after",
      changes[0]['money'] == [500, 999_999] && !changes[0].key?('items') &&
      e.map { |x| x['c'] } == %w[open setmoney changes open additem changes], e.inspect)
check("and each item it added or took, by how many",
      changes[1]['items'] == [['RARECANDY', 99]] && !changes[1].key?('money'), changes.inspect)
check("a command list outside the debug menu isn't reported", CommandList.new(%w[x]).getCommand(0) == 'x' && events.().empty?)

pbPokemonDebug(nil, caught)
look.()
e = take.()
check("the debug screen is reported with what it changed", e.length == 1 && e[0]['k'] == 'debug_pokemon' &&
      e[0]['c'] == ['iv'] && e[0]['s'] == 'RATTATA', e.inspect)

asked = $posts_now
$ev_edit = true
pbPokemonDebug(nil, caught)
$ev_edit = false
check("a Pokemon's debug screen is urgent, but waits for the overworld so a run of edits is one report",
      $posts_now == asked && W.urgent?)
look.()
e = take.()
check("an EV set in place (Reborn's EV/IV screen) is reported as changed", e.map { |x| x['c'] } == [['ev']], e.inspect)

$duplicate = true
pbPokemonDebug(nil, caught)
$duplicate = false
look.()
check("a duplicate of a Pokemon the player has is a copy", kinds.() == %w[debug_pokemon copy], events.().inspect)
take.()

ninjask = Mon.new(:NINJASK, 20)
$Trainer.party << ninjask
look.(); take.()
shedinja = ninjask.clone   # Evolution.rb: Shedinja is a copy of the Ninjask, made in play
shedinja.species = :SHEDINJA
$Trainer.party << shedinja
look.()
check("evolution's own copy (Shedinja) is the game's, not a duplicate", events.().empty?, events.().inspect)

edited = Mon.new(:MEW, 70)
edited.remove_instance_variable(:@draft_from)   # made outside the game: no stamp
$PokemonStorage.boxes[0].pokemon << edited
look.()
e = take.()
check("a Pokemon with no record of where it came from says so", e.length == 1 && e[0]['o'] == 'none')

care = Mon.new(:BULBASAUR, 7)
$PokemonGlobal.daycare[0] = [care, 7]
look.(); take.()
$PokemonGlobal.daycare[0] = [nil, 0]
$Trainer.party << care
look.()
check("a Pokemon back from the day care isn't new", events.().empty?)

# ---- settings ----
$game_switches[:Moneybags] = true
look.()
e = take.()
check("a code turned on is reported, by every name it has", e.length == 1 && e[0]['k'] == 'setting' &&
      e[0]['on'] == [%w[doublemoney moneybags]] && W.payload[0]['codes'] == [%w[doublemoney moneybags]], e.inspect)
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)], true).pbStartBattle
check("an online battle isn't the first battle under the new settings", events.().empty?)
PokeBattle_Battle.new([Foe.new('Julia')], []).pbStartBattle
e = take.()
check("the next battle is reported with the settings it's fought under", e.length == 1 && e[0]['k'] == 'battle' &&
      e[0]['vs'] == 'Gym Leader Julia' && e[0]['codes'] == [%w[doublemoney moneybags]], e.inspect)
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).pbStartBattle
check("and only that one", events.().empty?)
$game_switches[:Moneybags] = false
$game_switches[2001] = true
look.()
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).pbStartBattle
e = take.()
check("a change again: what went off and on, then the next battle (a wild one)",
      e[0]['off'] == [%w[doublemoney moneybags]] && e[0]['on'] == [['qolcode']] && e[1]['vs'] == 'wild RATTATA',
      e.inspect)

# ---- undrafted Pokemon taken into battle (MacLeod: a warning when one is on the team they battle with) ----
DraftRoster.instance_variable_set(:@bits, [0b10].pack('C*') + "\0" * 40)   # only Bulbasaur (1) is drafted
undrafted = $Trainer.party.reject { |p| p.dexnum == 1 }
PokeBattle_Battle.new([Foe.new('Julia')], []).pbStartBattle
e = take.()
check("a battle entered with undrafted Pokemon in the party names them and the opponent",
      e.length == 1 && e[0]['k'] == 'undrafted' && e[0]['vs'] == 'Gym Leader Julia' &&
      e[0]['team'].map { |m| m['s'] } == undrafted.map { |p| p.species.to_s }, e.inspect)
PokeBattle_Battle.new([Foe.new('Julia')], []).pbStartBattle
check("each one once a session", events.().empty?)
PokeBattle_Battle.new(nil, [], true).pbStartBattle
check("an online battle blocks nothing, so it's never reported", events.().empty?)
DraftRoster.instance_variable_set(:@bits, nil)

# ---- difficulty (the AllGen mod's Battle Mode) ----
# patch/Mods/AllGen Reborn.rb: the option, and the switches battles read, set from it as a save loads and as it
# changes in Options.
Options = Struct.new(:battleMode, :battlestyle)
def pbCheckDifficultySwitches
  3.times { |m| $game_switches[3002 + m] = ($Settings.battleMode == m) }
end
check("before the game's options load there's no difficulty", W.settings['difficulty'].nil?)
$Settings = Struct.new(:battlestyle).new(1)
check("Reborn without the AllGen mod plays as Reborn, with its Battle Style", W.settings['difficulty'] == 'Reborn (Set)')
$Settings = Options.new(0, 0)
check("with it, a save from before it set its switches plays as Reborn", W.settings['difficulty'] == 'Reborn (Shift)')
$Settings.battleMode = 2
pbCheckDifficultySwitches
look.()
check("with it, its Battle Mode is the difficulty; its first look is a change from none",
      W.payload[0]['difficulty'] == 'AnyGo (Shift)' && kinds.() == ['setting'], events.().inspect)
take.()
$Settings.battleMode = 0   # the option moved, the switches not yet: battles still play AnyGo
check("the difficulty is the one battles play on (the switches), not the option before they follow it",
      W.settings['difficulty'] == 'AnyGo (Shift)')
$Settings.battlestyle = 1
check("and Set as the Battle Style goes with it", W.settings['difficulty'] == 'AnyGo (Set)')
$Settings.battlestyle = 0
$Settings.battleMode = 2
$t += W::BADGE_AFTER + 1   # long after the battles above
$Trainer.badges = [true, true]
$Settings.battleMode = 1
pbCheckDifficultySwitches
look.()
e = take.()
check("switching Battle Mode in Options is a change of difficulty, with the badges the player had then",
      e.length == 1 && e[0]['k'] == 'setting' && e[0]['from'] == 'AnyGo (Shift)' && e[0]['to'] == 'AllGen (Shift)' && e[0]['b'] == 2,
      e.inspect)
$Settings.battleMode = 2
pbCheckDifficultySwitches
look.()
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).pbStartBattle   # the first battle under it
take.()

# ---- important wins ----
$Trainer.party[0].item = :LEFTOVERS
$Trainer.party[0].moves = %i[TACKLE VINEWHIP]
egg = Mon.new(:MEW, 1).tap { |m| m.eggsteps = 100 }
$Trainer.party << egg
fainted = Mon.new(:RATTATA, 12).tap { |m| m.status = :POISON }
$Trainer.party << fainted
look.(); take.()
W.urgent?   # what came before is done with
PokeBattle_Battle.new([Foe.new('Florinia')], []).pbStartBattle do   # the battle writes its damage to the party
  $Trainer.party[0].hp = 7
  $Trainer.party[0].status = :BURN
  fainted.hp = 0
end
look.()
check("a trainer battle won is nothing by itself", events.().empty?, events.().inspect)
f = W.ledger['events'].select(&fight)
check("but every trainer battle is a fight, with where, the difficulty it was fought on and how it went",
      f.length == 1 && f[0]['vs'] == 'Gym Leader Florinia' && f[0]['difficulty'] == 'AnyGo (Shift)' &&
      f[0]['result'] == 'won' && f[0]['b'] == 2 && !W.urgent?, f.inspect)
$Trainer.badges[2] = true   # the leader's event hands over the badge after the battle
look.()
e = take.()
win = e[0]
check("a badge after a won battle makes it a gym win, with the badge, the settings and where",
      e.length == 1 && win['k'] == 'win' && win['kind'] == 'gym' && win['vs'] == 'Gym Leader Florinia' &&
      win['badge'] == 2 && win['b'] == 3 && win['difficulty'] == 'AnyGo (Shift)', e.inspect)
lead = win['team'][0]
check("and the team that won it: each Pokemon with its held item and moves, eggs left out",
      win['team'].length == $Trainer.party.length - 1 && lead['s'] == 'BULBASAUR' && lead['item'] == 'LEFTOVERS' &&
      lead['moves'] == %w[TACKLE VINEWHIP] && win['team'].none? { |m| m['l'] == 1 }, win['team'].inspect)
check("with how each came out of it: HP left, its most and its status, none once fainted",
      [lead['hp'], lead['mhp'], lead['st']] == [7, 30, 'BURN'] &&
      win['team'].last.values_at('hp', 'mhp', 'st') == [0, 36, nil], win['team'].inspect)
check("an engine that numbers its statuses is read the same; a Pokemon with no HP to read sends none",
      W.vitals(Mon.new(:MEW, 5).tap { |m| m.status = 2 }) == { 'hp' => 15, 'mhp' => 15, 'st' => 'POISON' } &&
      W.vitals(Mon.new(:MEW, 5).tap { |m| m.status = 0 })['st'].nil? &&
      W.vitals(Mon.new(:MEW, 5).tap { |m| m.status = :NONE })['st'].nil? &&   # Tectonic's none
      W.vitals(Struct.new(:species).new(:MEW)) == {})
$Trainer.party.delete(egg)
$Trainer.party.delete(fainted)
fainted.hp = 36
$Trainer.party[0].hp, $Trainer.party[0].status = 30, nil
look.(); take.()

PokeBattle_Battle.new([Foe.new('Corey')], [], false, 2).pbStartBattle
$Trainer.badges[3] = true
look.()
check("a battle lost earns nothing, even with a badge after", events.().empty?, events.().inspect)
check("and is a fight lost", W.ledger['events'].select(&fight).map { |e| e['result'] } == ['lost'],
      W.ledger['events'].inspect)
PokeBattle_Battle.new([Foe.new('Shelly')], []).pbStartBattle
$t += W::BADGE_AFTER + 1
$Trainer.badges[4] = true
look.()
check("a badge long after the last win isn't that battle's", events.().empty?, events.().inspect)
PokeBattle_Battle.new([Foe.new('Shade')], []).pbStartBattle
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).pbStartBattle
look.()
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).pbStartBattle { $Trainer.badges[5] = true }
look.()
e = take.()
check("a wild battle between doesn't lose the gym it follows", e.map { |x| [x['kind'], x['vs'], x['badge']] } ==
      [['gym', 'Gym Leader Shade', 5]], e.inspect)

PokeBattle_Battle.new([Foe.new('Serra')], []).pbStartBattle
saveNew
other = Marshal.load($saves.last)
other[0].badges[6] = true   # another save, further along in badges but with less play
$t -= 100
load_save(Marshal.dump(other))
look.()
check("a battle won in one save is never a gym in another save loaded after it", kinds.().none?('win'),
      events.().inspect)
take.()
PokeBattle_Battle.new([Foe.new('Heather', 'Elite Four Wind Maiden')], []).pbStartBattle
PokeBattle_Battle.new([Foe.new('Ame', 'Reborn Champion')], []).pbStartBattle
e = take.()
check("an Elite Four member and the Champion are reported as they're beaten",
      e.map { |x| [x['k'], x['kind'], x['vs']] } == [%w[win elite4 Elite\ Four\ Wind\ Maiden\ Heather],
                                                      %w[win champion Reborn\ Champion\ Ame]], e.inspect)
PokeBattle_Battle.new([Foe.new('?????', '???')], []).pbStartBattle
PokeBattle_Battle.new([Foe.new('?????', '???'), Foe.new('?????', '???')], []).pbStartBattle
PokeBattle_Battle.new([Foe.new('Shelly', 'Bookworm'), Foe.new('Cain', 'Pretty Boy')], []).pbStartBattle
PokeBattle_Battle.new([Foe.new('Lin', 'Meteor Champion')], []).pbStartBattle
e = take.()
check("the Glass Workstation gauntlet's three fights are big fights, and Lin the Champion",
      e.select { |x| x['k'] == 'win' }.map { |x| [x['kind'], x['vs']] } ==
        [['boss', '??? ?????'], ['boss', '??? ????? & ??? ?????'], ['boss', 'Bookworm Shelly & Pretty Boy Cain'],
         ['champion', 'Meteor Champion Lin']], e.inspect)
PokeBattle_Battle.new([Foe.new('Lin', 'Meteor Champion')], [], true).pbStartBattle
check("never a battle against another player's game", events.().empty?, events.().inspect)

shift = ->(b) { b.shiftStyle = true; b }
$pick = 2
PokeBattle_Battle.new(nil, [Mon.new(:RATTATA, 3)]).tap(&shift).pbStartBattle do |b|
  b.pbSwitchPlayer(0, true, false)   # a forced replacement
  b.pbSwitchPlayer(0, false, true)   # a switch on the player's turn
end
check("a forced replacement and a switch on the player's turn aren't free switches", events.().empty?, events.().inspect)
PokeBattle_Battle.new([Foe.new('Lin', 'Meteor Champion')], [], true).tap(&shift).pbStartBattle { |b| b.pbSwitchPlayer(0, true, true) }
check("nor one in a battle against another player's game", events.().none? { |e| e['k'] == 'free_switch' },
      events.().inspect)
take.()
PokeBattle_Battle.new([Foe.new('Bennett', 'Ace Trainer')], [], false, 2).tap(&shift).pbStartBattle do |b|
  b.pbSwitchPlayer(0, true, true)
  $pick = -1
  b.pbSwitchPlayer(0, true, true)    # offered, then cancelled: nothing switched
  $pick = 0
  b.pbSwitchPlayer(0, true, true)
end
e = take.()
check("each battle's free switches are one event: who, how many, the difficulty",
      e.map { |x| [x['k'], x['vs'], x['n'], x['difficulty']] } ==
      [['free_switch', 'Ace Trainer Bennett', 2, 'AnyGo (Shift)']], e.inspect)
PokeBattle_Battle.new([Foe.new('Bennett', 'Ace Trainer')], []).pbStartBattle { |b| b.pbSwitchPlayer(0, true, true) }
check("Set style offers none, so nothing's counted", events.().none? { |x| x['k'] == 'free_switch' }, events.().inspect)
take.()
PokeBattle_Battle.new([Foe.new('Heather', 'Elite Four Wind Maiden')], []).tap(&shift).pbStartBattle { |b| b.pbSwitchPlayer(0, true, true) }
e = take.()
check("a win says the free switches taken in it", e.map { |x| [x['k'], x['switches'] || x['n']] } ==
      [['win', 1], ['free_switch', 1]], e.inspect)
$t = 3600   # the saves below start from the play time they did

# ---- saving and loading ----
saveNew
$t = 3600 + 2   # loaded again a moment later, at the play time it was written with
load_save($saves.last)
check("a save loaded as the connector wrote it reports nothing", events.().empty?, events.().inspect)

$t = 5000
saveNew
plain = $saves.last
$t = 5000 + 7200 + 30
# Played two hours and saved twice without the connector: the game counts the saves; the connector's stamp stays.
$game_system.save_count += 2
$saves << Marshal.dump([$Trainer, $PokemonStorage, $PokemonGlobal, $game_system.save_count])
load_save($saves.last)
e = take.()
check("a save played and saved without the connector reports the play time and saves it missed",
      e.length == 1 && e[0]['k'] == 'offline' && e[0]['secs'] == 7230 && e[0]['saves'] == 2, e.inspect)
load_save($saves.last)
again = take.()
check("the same save loaded again reports it with the same id, so the bot says it once",
      again.length == 1 && again[0]['i'] == e[0]['i'], again.inspect)

$t = 9000
saveNew
tampered = Marshal.load($saves.last)
tampered[0].party[0].level = 100
tampered[0].party[0].exp = 1_000_000
load_save(Marshal.dump(tampered))
e = take.()
check("a save whose Pokemon changed outside the game is reported as edited", e.map { |x| x['k'] } == ['edited'], e.inspect)

$t = 9500
saveNew
load_save($saves.last)
$t = 9500
check("a save loaded just as written reports nothing", events.().empty?, events.().inspect)

# ---- trades ----
pbStartTrade(0, :RATTATA, 'Ratty', 'Joey')
look.()
e = take.()
check("every event has its own id", e.map { |x| x['i'] }.uniq.length == e.length && e.all? { |x| x['i'].is_a?(String) })
check("a trade with an in-game character is reported, and what it gave is from that trade",
      e[0]['k'] == 'trade' && e[0]['with'] == 'Joey' && !e[0]['online'] && e[0]['gave']['s'] == 'BULBASAUR' &&
      e[1]['k'] == 'new' && e[1]['o'] == 'trade' && e[1]['w'] == 'Joey', e.inspect)
check("and it sends only what each Pokemon was", e[0]['gave'].keys.sort == %w[d f l s], e[0].inspect)
theirs = Marshal.load(Marshal.dump(Mon.new(:MEW, 30))).tap { |m| m.remove_instance_variable(:@draft_from) }
Scene_Trade.new('Josh', 1, theirs).execute_trade
look.()
e = take.()
check("an online trade is reported with the other player, and what came is from them",
      e[0]['k'] == 'trade' && e[0]['online'] && e[0]['with'] == 'Josh' && e[1]['o'] == 'online' && e[1]['w'] == 'Josh',
      e.inspect)
gave, got = e[0]['gave'], e[0]['got']
check("both Pokemon of an online trade go in full: who they are, IVs, EVs, and where this save had each from",
      got['pid'] == theirs.personalID && got['tid'] == 111 && got['iv'] == [10] * 6 && got['ev'] == [0] * 6 &&
      got['o'] == 'online' && gave['s'] == 'RATTATA' && gave['o'] == 'trade' && gave['pid'].is_a?(Integer), e.inspect)
nameless = Mon.new(:MEW, 5).tap { |m| m.remove_instance_variable(:@draft_from) }
detail = DraftGame.method(:mon_detail)
DraftGame.define_singleton_method(:mon_detail) { |_p| raise 'unreadable' }
part = W.traded_mon(nameless)
DraftGame.define_singleton_method(:mon_detail, detail)
W.ledger['known'][nameless.personalID] = 1   # held when the connector first saw the save: made before it was there
check("a traded Pokemon with no stamp that the save held from the start was held before the connector, not made outside",
      W.traded_mon(nameless)['o'] == 'held')
W.ledger['known'].delete(nameless.personalID)
check("a traded Pokemon whose detail can't be read still goes, without it, and the watch carries on",
      !W.off && part['s'] == 'MEW' && part['o'] == 'none' && !part.key?('pid'), part.inspect)

# ---- field moves ----
# HiddenMoves.rb: each overworld field move checks the badge (Reborn's BADGEFOR<move>) and a party Pokemon that knows
# it (pbCheckMove, Utilities.rb) or the golden item with the move's HM; debug mode skips the Pokemon. MacLeod's rule:
# only the HM (getTMFromMove's item) and the badge count, whoever knows the move.
def pbCheckMove(move) $Trainer.party.find { |m| m.moves.include?(move) } end
HIDDENMOVESCOUNTBADGES = false
BADGEFORCUT = 0
BADGEFORSTRENGTH = 3
BADGEFORFLY = 5
BADGEFORLAVASURF = 6
TMData = Struct.new(:item)
def getTMFromMove(move) { CUT: TMData.new(:HM01), STRENGTH: TMData.new(:HM04), FLY: TMData.new(:HM02) }[move] end
$PokemonBag.define_singleton_method(:pbHasItem?) { |item| $bag_counts[item].to_i > 0 }
def Kernel.pbCut
  return false unless $Trainer.badges[BADGEFORCUT]
  return false unless $DEBUG || pbCheckMove(:CUT) || ($PokemonBag.pbHasItem?(:GOLDENAXE) && $PokemonBag.pbHasItem?(:HM01))
  $cut_trees += 1
  true
end
FieldMap = Struct.new(:strengthUsed)
$PokemonMap = FieldMap.new(false)
def Kernel.pbStrength
  return true if $PokemonMap.strengthUsed   # Rejuvenation: "Strength made it possible...", while it's in force
  return false unless $DEBUG || pbCheckMove(:STRENGTH)
  $PokemonMap.strengthUsed = true
end
def Kernel.pbUseHiddenMove(pokemon, move) %i[FLY DIG].include?(move) end
DraftHook.install
$cut_trees = 0
$game_map = Struct.new(:map_id).new(14)
def pbGetMapNameFromId(id) { 14 => 'Route 1', 15 => 'Route 2' }[id] end
field = -> { events.().select { |e| e['k'] == 'field_move' } }
debug_was = $DEBUG
badges_was = $Trainer.badges
$Trainer.badges = [true]
$bag_counts[:HM01] = 1
cutter = Mon.new(:BULBASAUR, 20).tap { |m| m.moves = [:CUT] }
$Trainer.party << cutter
W.urgent?
check("a tree cut with HM01 and the badge is honest play: nothing to report", Kernel.pbCut && field.().empty? &&
      !W.urgent?)
$Trainer.party.delete(cutter)
$DEBUG = true
check("with HM01 and the badge, debug mode cutting with no Pokemon that knows Cut isn't flagged (MacLeod's rule)",
      Kernel.pbCut && field.().empty?)
$bag_counts[:HM01] = 0
check("without HM01, debug mode still cuts the tree", Kernel.pbCut && $cut_trees == 3)
e = field.()
check("and the use is noted: the move, the map, what the player lacks, and debug mode on",
      e.length == 1 && e[0]['move'] == 'CUT' && e[0]['map'] == 'Route 1' && e[0]['lacks'] == ['HM01'] &&
      e[0]['debug'] == true, e.inspect)
check("as something the admins should hear of at once", W.urgent?)
Kernel.pbCut
check("a second tree on the same map is the same report, not another", field.().length == 1)
$game_map.map_id = 15
Kernel.pbCut
check("but a tree on another map is another", field.().map { |x| x['map'] } == ['Route 1', 'Route 2'])
take.()
$DEBUG = debug_was
$game_map.map_id = 16
$Trainer.party << cutter
check("a Pokemon that knows Cut doesn't stand in for HM01: still noted, debug mode off", Kernel.pbCut &&
      field.().map { |x| [x['lacks'], x['debug']] } == [[['HM01'], false]], field.().inspect)
$Trainer.party.delete(cutter)
take.()
$DEBUG = true
Kernel.pbStrength
check("Strength without HM04 or its badge says both", field.().map { |x| [x['move'], x['lacks']] } ==
      [['STRENGTH', ['HM04', 'badge 4']]], field.().inspect)
take.()
$game_map.map_id = 17
check("and Strength answering yes while it's in force isn't another use", Kernel.pbStrength && field.().empty?)
$PokemonMap.strengthUsed = false
check("Fly from the party screen without HM02 or its badge is noted, whoever flies",
      Kernel.pbUseHiddenMove(cutter, :FLY) && field.().map { |x| [x['move'], x['lacks']] } ==
      [['FLY', ['HM02', 'badge 6']]], field.().inspect)
take.()
check("a move no badge gates (Dig) isn't judged", Kernel.pbUseHiddenMove(cutter, :DIG) && field.().empty?)
$DEBUG = debug_was
$Trainer.badges = badges_was
$bag_counts.delete(:HM01)
$game_map = nil

# ---- the game's files ----
require 'tmpdir'
require 'fileutils'
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    FileUtils.mkdir_p(['Scripts', 'patch/Mods', 'patch/Data'])
    File.write('Scripts/Battle.rb', 'x')
    File.write('patch/Mods/zzzz_draft_connector.rb', 'me')
    File.write('patch/Mods/zz_draft_connector_cheats.rb', 'not me')
    File.write('patch/Mods/aura.rb', 'a')
    files = DraftGame.game_files
    check("every patch file is a mod but the connector's own script, by its exact path",
          files['mods'].map(&:first) == ['patch/Mods/aura.rb', 'patch/Mods/zz_draft_connector_cheats.rb'],
          files['mods'].inspect)
  end
end

# ---- the post ----
debug_on = $DEBUG
$DEBUG = true
watch, count, files, led = W.payload
check("the post carries the session, debug mode, the version and the settings",
      watch['session'].match?(/\A\h{8}\z/) && watch['debug'] == true && watch['setup'] == false &&
      watch['version'] == 'test' && watch['codes'] == [['qolcode']] && count.zero? && led.equal?(W.ledger))
check("and the game's packs, by name, with only the codes the game has",
      watch['packs'] == { 'qol' => %w[qolcode doublemoney] }, watch['packs'].inspect)
check("and no roster while there's none", !watch.key?('roster'))
check("and nothing on Mega and Gigantamax while the game has no Split Mega/Gmax option", !watch.key?('mega'))
settings = $Settings
$Settings = Struct.new(:battleMode, :battlestyle, :splitMegaGmax).new(0, 0, 0)
check("AllGen's Split Mega/Gmax off: one Mega Evolution or Gigantamax a battle", W.payload[0]['mega'] == 'shared')
$Settings.splitMegaGmax = 1
check("and on: one of each", W.payload[0]['mega'] == 'apart')
$Settings = settings
DraftRoster.bits = DraftRoster.parse(DraftRoster::PREFIX + 'Ag==')   # Bulbasaur (1) drafted, Rattata (19) not
DraftRoster.roster_id = '555'
launched = DraftRoster.instance_variable_get(:@launched)
rep = W.payload[0]['roster']
check("and the roster in use: its digest, how long it's gone unconfirmed, its message and the bitset itself",
      rep.keys == %w[digest since id bits] && rep['id'] == '555' && DraftRoster.parse(DraftRoster::PREFIX + rep['bits']) ==
      DraftRoster.bits && rep['digest'] == DraftRoster.digest(DraftRoster.bits), rep.inspect)
DraftRoster.instance_variable_set(:@launched, Time.now.to_i - DraftRoster::UNCONFIRMED)
rep = W.payload[0]['roster']
check("unconfirmed for half an hour, it also lists every Pokemon it lets battle, in detail and where it's kept",
      rep['mons'].map { |m| [m['s'], m['at']] } == [%w[BULBASAUR Party]] && rep['mons'][0]['iv'].length == 6,
      rep.inspect)
detail = DraftGame.method(:mon_detail)
DraftGame.define_singleton_method(:mon_detail) { |_p| raise 'unreadable' }
rep = W.payload[0]['roster']
check("Pokemon that can't be read are left out, and the watch carries on", !W.off && !rep.key?('mons') &&
      rep['digest'], rep.inspect)
DraftGame.define_singleton_method(:mon_detail, detail)
DraftRoster.instance_variable_set(:@launched, launched)
DraftRoster.bits = nil
DraftRoster.roster_id = nil
saved = watch['saved']
check("and the last save: when (real time), at what play time, and which save it was",
      saved.is_a?(Hash) && (Time.now.to_i - saved['at']).between?(0, 60) && saved['play'] == $t &&
      saved['count'] == $game_system.save_count, saved.inspect)
before = W.fingerprint
saveNew
check("saving changes the fingerprint, so the post after a save goes out", W.fingerprint != before)
$DEBUG = debug_on
W.files = { 'game' => 'abc', 'mods' => [['patch/Mods/aura.rb', '1-2']] }
files = W.payload[2].include?('files')
check("the game's files ride on a post until one carrying them is accepted", files)
W.acked(0, %w[files], W.ledger)
check("then not again this launch", !W.payload[2].include?('files'))
fp = W.fingerprint
W.note('debug_menu', 'c' => 'open')
check("something new changes the post's fingerprint", W.fingerprint != fp)
fp = W.fingerprint
W.acked(1, [], W.ledger)
look.()
check("and its acceptance doesn't (no second post for nothing)", W.fingerprint == fp && events.().empty?)
70.times { W.note('debug_menu', 'c' => 'x') }
fp = W.fingerprint
W.acked(W.payload[1], [], W.ledger)
look.()
check("a post that left events waiting changes the fingerprint, so the rest follow without waiting for news",
      W.ledger['events'].length == 20 && W.fingerprint != fp, W.ledger['events'].length.to_s)
fp = W.fingerprint
W.acked(W.payload[1], [], W.ledger)
look.()
check("and once the last of them is accepted nothing more goes", W.ledger['events'].empty? && W.fingerprint == fp)

check("JSON for the payload", W.json({ 'a' => [1, 'x"y', nil, true], 'b' => :sym }) == '{"a":[1,"x\"y",null,true],"b":"sym"}')

before = W.ledger
W.look({ 'trainer' => 'Aby', 'draft' => 'draft2', 'code' => 'other' }, DraftGame.held)
check("linking the save to another draft starts a fresh record",
      W.ledger.equal?(before) && kinds.() == ['start'] && W.ledger['link'] == %w[Aby draft2])
check("with a baseline of its own for that draft", W.ledger['baseline'].is_a?(Hash))
DraftGame.define_singleton_method(:places) { raise 'no boxes' }
W.ledger.delete('start')
W.look({ 'trainer' => 'Aby', 'draft' => 'draft2', 'code' => 'other' }, DraftGame.held)
check("a baseline that can't be read is left out, and the watch carries on", !W.off &&
      W.ledger['baseline'].nil? && W.ledger['start'])

# ---- never into the game ----
DraftGame.define_singleton_method(:mon_id) { |_| raise 'boom' }
look.()
check("a fault in the watch switches it off, and never reaches the game", W.off)
check("and every post after it says so, with the fault, so the admins know it saw nothing more",
      W.payload[0]['fault'] == 'RuntimeError: boom' && W.fingerprint.last == true, W.payload[0].inspect)
check("the game's own methods still run under its hooks", saveNew == true && pbStartTrade(0, :MEW, 'M', 'Joey').is_a?(Mon))
