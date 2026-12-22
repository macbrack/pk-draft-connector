# Pokemon Reborn (games/reborn/, with the engine code it shares with Rejuvenation in games/rebornverse/): what it
# sends, when the player is playing as someone else, its battle blocking (a battle-long mark the battle treats as
# unable to fight) and its marks (box icons, summary pages, the DRAFTED banner, the Options entry), against stand-ins
# for the game's own classes (Scripts/ and the AllGen mod's patch/Mods/, which keep these names).
# The Options screen exists before the mods load (the connector wraps its initOptions at load).
class PokemonOptionScene
  def initOptions; [:autorunning]; end
end
require_relative 'support/reborn'

check("the script is built where Reborn loads mods, after AllGen's own files",
      GAMES['reborn'][:script] == 'patch/Mods/zzzz_draft_connector.rb' && File.file?(REBORN_SCRIPT))
check("its marks and banners are built into patch/Graphics, where the marks look for them",
      %w[badge cross banner banner_undrafted].all? { |f| File.file?(File.join(REBORN_DIR, 'patch', "Graphics/Pictures/Draft/#{f}.png")) })

R = DraftRoster
def roster(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  bits.pack('C*')
end

# Scripts/Pokemon.rb (AllGen's patch/Mods/Pokemon.rb has the same names).
class PokeBattle_Pokemon
  attr_accessor :species, :form, :level, :hp, :name, :eggsteps, :dexnum
  def initialize(species, dexnum, form: 0, egg: false, hp: 10)
    @species, @dexnum, @form, @eggsteps, @hp, @level, @name = species, dexnum, form, egg ? 100 : 0, hp, 12,
                                                               species.to_s.capitalize
  end
  def isEgg?; @eggsteps > 0; end
end
DraftHook.install
Mon = PokeBattle_Pokemon
rat, raticate, pika, egg = Mon.new(:RATTATA, 19), Mon.new(:RATICATE, 20, form: 1), Mon.new(:PIKACHU, 25), Mon.new(:RATTATA, 19, egg: true)
boxed = Mon.new(:SPRIGATITO, 906)

# Scripts/Battle_Trainer.rb, Pokedex.rb, Storage.rb, Map.rb.
Dex = Struct.new(:getOwnedCount, :getSeenCount)
class Trainer
  attr_accessor :name, :id, :badges, :money, :party, :pokedex, :tempname, :tempmoney, :tempbadges, :tempid
  def numbadges; @badges.count { |b| b }; end
  def publicID(id = nil) (id || @id) & 0xFFFF end
end
$Trainer = Trainer.new.tap do |t|
  t.name, t.id, t.badges, t.money, t.party, t.pokedex = 'Aby', 0x1234ABCD, [true, nil, true], 3000, [rat, raticate, pika, egg], Dex.new(40, 90)
end
Box = Struct.new(:pokemon)
Storage = Struct.new(:boxes) { def contains?(p) boxes.any? { |b| b.pokemon.any? { |q| q.equal?(p) } } end }
$PokemonStorage = Storage.new([Box.new([boxed, nil])])
$PokemonGlobal = Struct.new(:challenge, :pokemonSelectionOriginalParty, :snagMachine, :draft_checks_hidden, :draft_marks_style).new
$game_switches = {}

# Scripts/Utilities.rb: the story's way to show the player as someone else, and back.
def loadTrainerCard(trainername, trainermoney = 0, trainerbadges = 0, trainerid = $Trainer.id)
  $Trainer.tempname, $Trainer.tempmoney, $Trainer.tempbadges, $Trainer.tempid = $Trainer.name, $Trainer.money, $Trainer.badges, $Trainer.id
  $Trainer.name, $Trainer.money = trainername, trainermoney
  $Trainer.badges = (0...17).map { |i| i < trainerbadges ? true : nil }
  $Trainer.id = trainerid
end
def restoreTrainerCard
  $Trainer.name, $Trainer.money, $Trainer.badges, $Trainer.id = $Trainer.tempname, $Trainer.tempmoney, $Trainer.tempbadges, $Trainer.tempid
end

# ---- what it sends ----
check("it sends each Pokemon's dex number (the Reborn dataset's species id), key, form and level",
      DraftGame.entry(raticate) == [20, 'RATICATE', 1, 12] && DraftGame.entry(boxed) == [906, 'SPRIGATITO', 0, 12])
check("the party and every box; eggs are the tracker's to skip",
      DraftGame.party == [rat, raticate, pika, egg] && DraftGame.boxed == [boxed] && DraftGame.egg?(egg))
check("badges, name, ID and the trainer card (one set of badge pictures)",
      DraftGame.badges == [0, 2] && DraftGame.badge_count == 2 && DraftGame.trainer_name == 'Aby' &&
      DraftGame.player_id == 0x1234ABCD &&
      DraftGame.card.slice('badge_art', 'id', 'money', 'owned', 'seen') ==
        { 'badge_art' => 0, 'id' => 0xABCD, 'money' => 3000, 'owned' => 40, 'seen' => 90 })

check("a new save is the player themselves", !DraftGame.other_character?)
loadTrainerCard('Ame', 0, 18, 777)
check("while the story shows them as someone else, nothing is theirs, and their own trainer ID still names the save",
      DraftGame.other_character? && DraftGame.player_id == 0x1234ABCD)
R.bits = roster([19])
check("so the draft isn't in force meanwhile", !R.in_force?)
restoreTrainerCard
check("once the card is restored they're themselves again, though the game leaves the temp fields set",
      !DraftGame.other_character? && !$Trainer.tempbadges.nil? && R.in_force?)
$Trainer.badges = $Trainer.badges.dup
check("a later change to their badges alone never leaves them stuck as someone else", !DraftGame.other_character?)

# ---- battle blocking ----
$said = []
module Kernel
  def self.pbMessage(text) $said << text end
end
# Battle.rb: the player's (combined) party is @party1, their own first and a partner's after.
class PokeBattle_Battle
  attr_reader :decision, :sent, :count
  def initialize(party1, online: false) @party1, @online = party1, online end
  def isOnline?; @online; end
  def pbParty(_idx) @party1 end
  def pbPokemonCount(party) party.count { |p| p && p.hp > 0 && !p.isEgg? } end
  def pbAllFainted?(party) pbPokemonCount(party) == 0 end
  def pbFindNextUnfainted(party, start, finish = -1)
    finish = party.length if finish < 0
    (start...finish).find { |i| party[i] && party[i].hp > 0 && !party[i].isEgg? } || -1
  end
  def pbDisplayPaused(text) $said << text end
  def pbCanSwitchLax?(_idx, _to, _show) :base end
  def pbStartBattle(canlose = false)   # what the battle sees while it runs
    @sent, @count = pbFindNextUnfainted(@party1, 0), pbPokemonCount(@party1)
    @decision = 1
  end
end
DraftHook.install

R.bits = roster([19, 20])   # Rattata's family
partner = Mon.new(:PIKACHU, 25)
battle = PokeBattle_Battle.new($Trainer.party + [partner])
check("a battle starts with the undrafted Pikachu not counted as able, the partner's untouched",
      battle.pbStartBattle == 1 && battle.count == 3 && battle.sent == 0)
check("and the mark comes off when it ends, leaving nothing in the save",
      !pika.draft_blocked && !pika.instance_variable_defined?(:@draft_blocked) && battle.pbPokemonCount([pika]) == 1)

R.forms = R.parse_forms('draft-forms v1 20:1')   # Alolan Raticate is another family's (regional forms drafted apart)
battle = PokeBattle_Battle.new($Trainer.party)
check("a form of another family is kept out like an undrafted species: Alolan Raticate isn't counted as able",
      battle.pbStartBattle == 1 && battle.count == 1 && battle.sent == 0)
R.forms = {}

lead = Mon.new(:PIKACHU, 25)
$Trainer.party = [lead, rat]
check("the first Pokemon sent out is the first drafted one",
      PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).sent == 1)
$Trainer.party = [rat, raticate, pika, egg]

pika.draft_blocked = true
mid = PokeBattle_Battle.new($Trainer.party)
mid.instance_variable_set(:@draft_marked, [pika])
$said.clear
check("switching to a marked Pokemon says it isn't responding; others go to the game's own check",
      mid.pbCanSwitchLax?(0, 2, true) == false && $said == ["Pikachu isn't responding!"] &&
      mid.pbCanSwitchLax?(0, 2, false) == false && $said.size == 1 &&
      mid.pbCanSwitchLax?(0, 0, true) == :base && mid.pbCanSwitchLax?(0, -1, true) == :base)
check("while marks are on, a marked Pokemon doesn't count toward 'all fainted'", mid.pbPokemonCount([pika]) == 0)
check("and is skipped when choosing who goes out", mid.pbFindNextUnfainted([pika, rat], 0) == 1 &&
      mid.pbFindNextUnfainted([pika], 0) == -1)
R.unblock([pika])

R.bits = roster([906])   # only Sprigatito, which is boxed: nobody in the party
$said.clear
lost = PokeBattle_Battle.new($Trainer.party)
check("with no drafted Pokemon able to fight, the battle is lost at once",
      lost.pbStartBattle == 2 && lost.decision == 2 && lost.sent.nil? && $said.last.include?('no drafted') &&
      $Trainer.party.none? { |p| p.instance_variable_defined?(:@draft_blocked) })

R.bits = roster([])
check("an empty roster blocks nothing", PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).count == 3)

R.bits = roster([19])
check("an online battle against another player blocks nothing (both games must play it the same)",
      PokeBattle_Battle.new($Trainer.party, online: true).tap(&:pbStartBattle).count == 3)

# A draft requiring a newer connector, past its hour (core/update.rb): every Pokemon of the player's kept out
was = DraftGame.method(:connector_version)
DraftGame.define_singleton_method(:connector_version) { '1.11.0' }
DraftUpdate.need = ['1.12.0', 0]
R.bits = roster([])
$said.clear
check("an out-of-date connector past its hour loses the battle at once, saying why",
      PokeBattle_Battle.new($Trainer.party).pbStartBattle == 2 && $said.last.to_s.include?('1.12.0'))
check("an online battle against another player still blocks nothing",
      PokeBattle_Battle.new($Trainer.party, online: true).tap(&:pbStartBattle).count == 3)
DraftUpdate.need = nil
DraftGame.define_singleton_method(:connector_version, was)
R.bits = roster([19])

loadTrainerCard('Ame', 0, 18)
check("nothing is blocked while the player is someone else",
      PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).count == 3)
restoreTrainerCard

# OrgBattle.rb: a challenge keeps the real party as @oldParty (no reader) and puts the challenge's in $Trainer.party.
real = $Trainer.party
rental = Mon.new(:PIKACHU, 25)
data = Object.new.tap { |d| d.instance_variable_set(:@oldParty, real); d.define_singleton_method(:inProgress) { true } }
$PokemonGlobal.challenge = Object.new.tap { |c| c.instance_variable_set(:@bc, data) }
$Trainer.party = [rental]
check("a Battle Factory's rentals are lent, not the player's: never blocked",
      PokeBattle_Battle.new([rental]).tap(&:pbStartBattle).count == 1)
$Trainer.party = [rat, pika]   # the Battle Tower: picked from the player's own party
check("a challenge fought with the player's own Pokemon (the Battle Tower) still blocks",
      PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).count == 1)
data.define_singleton_method(:inProgress) { false }
$Trainer.party = [rental]
check("once the challenge is over its old party no longer counts: the party is the player's own again",
      PokeBattle_Battle.new([rental]).pbStartBattle == 2)
$PokemonGlobal.challenge = nil
$PokemonGlobal.pokemonSelectionOriginalParty = real   # Selection.rb: a choice of the player's own
$Trainer.party = [pika, rat]
check("a Pokemon selection is the player's own: blocked",
      PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).count == 1)
$PokemonGlobal.pokemonSelectionOriginalParty = nil
$Trainer.party = real

# ---- marks ----
check("a save that never picked a choice shows Both", DraftMarks.style == :both)
DraftMarks.style = :checks   # the checks below are Checks'; Red X, Both and Hide come after
$drawn = []
def pbDrawImagePositions(bitmap, spots) spots.each { |s| $drawn << [bitmap, *s[0, 3]] } end
Bmp = Struct.new(:width, :height)
class PokemonBoxIcon   # Storage.rb: a fresh two-frame bitmap per icon (pbPokemonIconBitmap)
  attr_accessor :bitmap
  def initialize(pokemon, viewport = nil) @bitmap = pokemon ? Bmp.new(128, 64) : nil end
end
DraftHook.install
R.bits = roster([19, 20, 906])
icon = ->(mon) { $drawn.clear; PokemonBoxIcon.new(mon); $drawn.dup }
drawn = icon.(rat)
check("a drafted Pokemon's box icon gets the badge on both frames",
      drawn.map { |d| d[1..] } == [[DraftMarks::BADGE, 42, 44], [DraftMarks::BADGE, 106, 44]])
check("undrafted, egg, empty and other people's icons get none; boxed ones do",
      icon.(pika).empty? && icon.(egg).empty? && icon.(nil).empty? && icon.(Mon.new(:RATTATA, 19)).empty? &&
      icon.(boxed).size == 2)

Overlay = Struct.new(:bitmap)
class PokemonSummaryScene   # Summary.rb: every page with the shiny star redraws the overlay whole
  def initialize; @sprites = { 'overlay' => Overlay.new(:overlay) }; end
  %i[drawPageOne drawPageTwo drawPageThree drawPageFour drawPageFive drawAbilPage drawZMovePage].each do |m|
    define_method(m) { |_pokemon| $drawn << m }
  end
end
DraftHook.install
pages = %i[drawPageOne drawPageTwo drawPageThree drawPageFour drawPageFive drawAbilPage drawZMovePage]
summary = ->(mon, page) { $drawn.clear; PokemonSummaryScene.new.send(page, mon); $drawn.dup }
check("every summary page draws the badge under the shiny star, after the page",
      pages.all? { |pg| summary.(rat, pg) == [pg, [:overlay, DraftMarks::BADGE, 4, 158]] })
check("not for an undrafted Pokemon or an egg", summary.(pika, :drawPageOne) == [:drawPageOne] &&
      summary.(egg, :drawPageOne) == [:drawPageOne])
$PokemonGlobal.draft_checks_hidden = true
check("hidden checks draw no badge", icon.(rat).empty? && summary.(rat, :drawPageTwo) == [:drawPageTwo])
$PokemonGlobal.draft_checks_hidden = nil
$PokemonGlobal.draft_marks_style = :crosses
check("Red X: an undrafted Pokemon of the player's gets the red X on its icon and every summary page",
      icon.(pika).map { |d| d[1..] } == [[DraftMarks::CROSS, 42, 44], [DraftMarks::CROSS, 106, 44]] &&
      pages.all? { |pg| summary.(pika, pg) == [pg, [:overlay, DraftMarks::CROSS, 4, 158]] })
check("Red X: drafted ones, eggs, empty slots and other people's Pokemon get nothing",
      icon.(rat).empty? && summary.(rat, :drawPageOne) == [:drawPageOne] && icon.(egg).empty? &&
      icon.(nil).empty? && icon.(Mon.new(:PIKACHU, 25)).empty?)
$PokemonGlobal.draft_marks_style = :both
check("Both: the gold check on drafted Pokemon and the red X on undrafted ones",
      icon.(rat).map { |d| d[1] } == [DraftMarks::BADGE] * 2 && icon.(pika).map { |d| d[1] } == [DraftMarks::CROSS] * 2 &&
      summary.(pika, :drawPageOne) == [:drawPageOne, [:overlay, DraftMarks::CROSS, 4, 158]] && icon.(egg).empty?)
$PokemonGlobal.draft_marks_style = :checks

# Battle.rb, Battler.rb, Battle_Scene.rb, PBScene.rb.
module PBScene
  HPGAUGE_X = 102
  HPGAUGE_Y = 40
end
Fight = Struct.new(:opponent, :online) do
  def pbIsOpposing?(index) index.odd? end
  def isOnline?; online; end
end
Battler = Struct.new(:pokemon, :battle, :index, :shadow, :issossmon, :isbossmon, :capturable, :shieldCount, :effects) do
  def isShadow?; shadow; end
end
foe = ->(mon, battle, **o) { Battler.new(mon, battle, o.fetch(:index, 1), o[:shadow], o[:sos], o[:boss], o[:capturable], o.fetch(:shields, 0), o.fetch(:effects, {})) }
class PokemonDataBox
  attr_accessor :bitmap
  def initialize(battler) @battler, @spritebaseX, @spritebaseY, @bitmap = battler, 16, 0, :box end
  def refresh(loopstop = false) $drawn << :base end
end
DraftHook.install
box = ->(battler) { $drawn.clear; PokemonDataBox.new(battler).refresh; $drawn.dup }
wild, trainer = Fight.new(nil, false), Fight.new(:trainer, false)
check("a wild drafted foe gets the DRAFTED banner just under its HP bar",
      box.(foe.(rat, wild)) == [:base, [:box, DraftMarks::BANNER, 16 + 102, 46]])
check("it goes by who the box shows (Illusion's disguise)",
      box.(foe.(pika, wild, effects: { Illusion: Struct.new(:pokemon).new(rat) })).size == 2 &&
      box.(foe.(rat, wild, effects: { Illusion: Struct.new(:pokemon).new(pika) })) == [:base])
check("nothing for an undrafted foe, the player's own side, a trainer's Pokemon or an online battle",
      box.(foe.(pika, wild)) == [:base] && box.(foe.(rat, wild, index: 0)) == [:base] &&
      box.(foe.(rat, trainer)) == [:base] && box.(foe.(rat, Fight.new(nil, true))) == [:base])
check("a trainer's Shadow Pokemon only once the player has the Snag Machine",
      box.(foe.(rat, trainer, shadow: true)) == [:base] &&
      ($PokemonGlobal.snagMachine = true; box.(foe.(rat, trainer, shadow: true)).size == 2))
check("nothing for an SOS ally, a boss with shields up or one not meant to be caught; a boss to catch, yes",
      box.(foe.(rat, wild, sos: true)) == [:base] && box.(foe.(rat, wild, boss: true, capturable: true, shields: 2)) == [:base] &&
      box.(foe.(rat, wild, boss: true, capturable: false)) == [:base] &&
      box.(foe.(rat, wild, boss: true, capturable: true)).size == 2)
$game_switches[:No_Catching] = true
check("nothing while the story turns catching off", box.(foe.(rat, wild)) == [:base])
$game_switches[:No_Catching] = false
$PokemonGlobal.draft_checks_hidden = true
check("Hide leaves the battle banner as it was", box.(foe.(rat, wild)) == [:base, [:box, DraftMarks::BANNER, 118, 46]])
DraftMarks.style = :crosses
check("Red X: an undrafted foe the player can catch gets the UNDRAFTED banner in the same place; a drafted one none",
      box.(foe.(pika, wild)) == [:base, [:box, DraftMarks::UNDRAFTED_BANNER, 118, 46]] && box.(foe.(rat, wild)) == [:base])
check("Red X: still nothing on foes that can't be caught",
      box.(foe.(pika, trainer)) == [:base] && box.(foe.(pika, wild, sos: true)) == [:base])
DraftMarks.style = :both
check("Both: DRAFTED on a drafted foe and UNDRAFTED on an undrafted one",
      box.(foe.(rat, wild)) == [:base, [:box, DraftMarks::BANNER, 118, 46]] &&
      box.(foe.(pika, wild)) == [:base, [:box, DraftMarks::UNDRAFTED_BANNER, 118, 46]])
DraftMarks.style = :checks

class EnumOption   # Options.rb
  attr_reader :name, :values, :get, :set, :description
  def initialize(name, values, get, set, description = '') @name, @values, @get, @set, @description = name, values, get, set, description end
end
# A mod loaded after the connector aliases initOptions over ours (as AllGen's Split Mega mod would on a reset);
# that used to recurse forever.
class PokemonOptionScene
  alias_method :split_mega_old_initOptions, :initOptions
  def initOptions; split_mega_old_initOptions; end
end
draft = PokemonOptionScene.new.initOptions
check("Options lists Draft Checks after the game's own", draft.first == :autorunning &&
      draft.last.name == 'Draft Checks' && draft.last.values == ['Checks', 'Red X', 'Both', 'Hide'] && draft.last.get.call == 0)
draft.last.set.call(1)
check("Red X saves it with the game", $PokemonGlobal.draft_marks_style == :crosses &&
      $PokemonGlobal.draft_checks_hidden == false && DraftMarks.style == :crosses && draft.last.get.call == 1)
draft.last.set.call(2)
check("Both saves it with the game", $PokemonGlobal.draft_marks_style == :both && DraftMarks.style == :both &&
      draft.last.get.call == 2)
draft.last.set.call(3)
check("Hide saves it in the older save field, which older connectors read too",
      $PokemonGlobal.draft_checks_hidden == true && DraftMarks.style == :hidden && draft.last.get.call == 3)
draft.last.set.call(0)
check("Checks is saved too, so it isn't taken for the default", !$PokemonGlobal.draft_checks_hidden &&
      $PokemonGlobal.draft_marks_style == :checks &&
      DraftMarks.style == :checks)
R.bits = roster([])
check("without a draft in force the option isn't there", PokemonOptionScene.new.initOptions == [:autorunning])

# Saving claims the link (the top-level pbSave, true once the file is written; AllGen keeps it).
def pbSave(safesave = false) $save_works end
DraftHook.install
check_save_claims("A Reborn save") { |works| $save_works = works; pbSave }

# An F12 reset: mkxp-z runs every script again in the same Ruby. The base scripts define the summary pages and the
# Options list afresh, AllGen's mods wrap them again by plain alias (Battle_GmaxMove.rb drawPageFive and
# drawZMovePage, Split Mega's initOptions), then the connector loads again. Prepended hooks used to make each of
# those aliases recurse forever (stack level too deep) the first time the page or the Options opened.
class PokemonSummaryScene
  %i[drawPageOne drawPageTwo drawPageThree drawPageFour drawPageFive drawAbilPage drawZMovePage].each do |m|
    define_method(m) { |_pokemon| $drawn << m }
  end
  alias __gmax_drawPageFive drawPageFive
  def drawPageFive(pokemon) __gmax_drawPageFive(pokemon); $drawn << :gmax_button end
  alias __gmax_drawZMovePage drawZMovePage
  def drawZMovePage(pokemon) __gmax_drawZMovePage(pokemon) end
end
class PokemonOptionScene
  def initOptions; [:autorunning]; end
  alias splitgmax_orig_initOptions initOptions
  def initOptions; splitgmax_orig_initOptions + [:split_mega]; end
end
load REBORN_SCRIPT
R.bits = roster([19])
pages_ok = begin
  summary.(rat, :drawPageFive) == [:drawPageFive, :gmax_button, [:overlay, DraftMarks::BADGE, 4, 158]] &&
    summary.(rat, :drawZMovePage) == [:drawZMovePage, [:overlay, DraftMarks::BADGE, 4, 158]] &&
    summary.(rat, :drawPageOne) == [:drawPageOne, [:overlay, DraftMarks::BADGE, 4, 158]]
rescue SystemStackError
  false
end
check("after an F12 reset the summary pages AllGen wraps still open, the badge drawn once", pages_ok)
options = begin
  PokemonOptionScene.new.initOptions
rescue SystemStackError
  []
end
check("after an F12 reset the Options open with Split Mega's entry and Draft Checks once",
      options[0, 2] == [:autorunning, :split_mega] && options.count { |o| o.respond_to?(:name) && o.name == 'Draft Checks' } == 1)
load REBORN_SCRIPT
R.bits = roster([19])   # read again from its cache on the next map frame
check("a second reset that defines nothing again leaves each hook on once",
      summary.(rat, :drawPageTwo) == [:drawPageTwo, [:overlay, DraftMarks::BADGE, 4, 158]] &&
      PokemonOptionScene.new.initOptions.count { |o| o.respond_to?(:name) && o.name == 'Draft Checks' } == 1)
