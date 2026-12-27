# Pokemon Tectonic (games/tectonic/): what it sends (the game's own numbers, keys and forms; its trainer card), its
# battle blocking (a mark that makes Pokemon#able? false for the battle) and its marks (box icons, summary, wild
# databoxes, the Options entry), against stand-ins for the game's own classes.
require_relative 'support/tectonic'

check("the plugin is built into Plugins/Draft Connector with a meta.txt that loads it after the game's plugins",
      File.file?(TEC_SCRIPT) && File.read(File.join(TEC_DIR, 'Plugins/Draft Connector/meta.txt'))
        .match?(/\AName\s+= Draft Connector\nVersion\s+= test\nRequires\s+= Chasm Modding Base\n/))
check("its check and red X are built into Graphics, where the marks look for them",
      [DraftMarks::BADGE, DraftMarks::CROSS].all? { |f| File.file?(File.join(TEC_DIR, "#{f}.png")) } &&
      !Dir.exist?(File.join(TEC_DIR, 'patch')))

R = DraftRoster
def roster(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  bits.pack('C*')
end

# GameData::Species: the game's numbers are pokemon.txt's order (RATTATA 21, ARATTATA 23 in the real game).
module GameData
  class Species
    NUMBERS = { RATTATA: 21, ARATTATA: 23, PIKACHU: 30, RAICHU: 31 }.freeze
    def self.try_get(sym) NUMBERS.key?(sym) ? Struct.new(:id_number).new(NUMBERS[sym]) : nil end
  end
end

class Pokemon
  attr_accessor :species, :form, :level, :hp, :name
  def initialize(species, form: 0, egg: false, hp: 10)
    @species, @form, @egg, @hp, @level, @name = species, form, egg, hp, 12, species.to_s.capitalize
  end
  def egg?; @egg; end
  def able?(ignore_pacifist = false, params = []) !egg? && @hp > 0 end
end
DraftHook.install

Box = Struct.new(:pokemon, :donation) { def isDonationBox?; donation; end }
rat, arat, pika, egg = Pokemon.new(:RATTATA), Pokemon.new(:ARATTATA, form: 0), Pokemon.new(:PIKACHU), Pokemon.new(:RATTATA, egg: true)
boxed, given = Pokemon.new(:RAICHU, form: 1), Pokemon.new(:PIKACHU)
Dex = Struct.new(:owned_count, :seen_count)
$Trainer = Struct.new(:name, :party, :id, :badges, :money, :pokedex, :trainer_type) do
  def badge_count; badges.count(true); end
  def public_ID; id & 0xFFFF; end
end.new('Aby', [rat, arat, pika, egg], 0x1234ABCD, [true, false, true], 5000, Dex.new(40, 90), :PLAYER)
$PokemonStorage = Struct.new(:boxes).new([Box.new([boxed, nil], false), Box.new([given], true)])
$PokemonGlobal = Struct.new(:challenge, :draft_checks_hidden, :draft_marks_style).new

check("it sends the game's own number, key, form and level of each Pokemon",
      DraftGame.entry(arat) == [23, 'ARATTATA', 0, 12] && DraftGame.entry(boxed) == [31, 'RAICHU', 1, 12])
check("a species the game doesn't have is sent as number 0 with its key (the bot leaves out keys it lacks)",
      DraftGame.entry(Pokemon.new(:NEWMON))[0].nil? &&
      DraftTracker.payload({ 'code' => 'c' }, [[DraftGame.entry(Pokemon.new(:NEWMON))], [], [], nil], {})
                  .include?('"party":[{"d":0,"s":"NEWMON","f":0,"l":12}]'))
check("the boxes leave out the donation boxes", DraftGame.boxed == [boxed])
check("a box keeps its place in the PC and its slot; the donation box is left out",
      DraftGame.storage == [[0, 'Box 1', 2, [[0, boxed]]]])
check("the payload carries them as the bot's spec says, the party with each one's name and HP", DraftTracker.payload({ 'code' => 'c' }, DraftTracker.collect, {})
      .include?('"party":[{"d":21,"s":"RATTATA","f":0,"l":12,"n":"Rattata","hp":10},{"d":23,"s":"ARATTATA","f":0,"l":12,"n":"Arattata","hp":10},{"d":30,"s":"PIKACHU","f":0,"l":12,"n":"Pikachu","hp":10}],"boxes":[{"d":31,"s":"RAICHU","f":1,"l":12,"b":0,"p":0}],"pc":[{"i":0,"name":"Box 1","size":2}]'))
def pika.shiny?; true; end
check("a shiny is sent as one, the rest as before", DraftGame.shiny?(pika) == true && DraftGame.shiny?(rat).nil? &&
      DraftTracker.payload({ 'code' => 'c' }, DraftTracker.collect, {})
                  .include?('{"d":23,"s":"ARATTATA","f":0,"l":12,"n":"Arattata","hp":10},{"d":30,"s":"PIKACHU","f":0,"l":12,"shiny":true,"n":"Pikachu","hp":10}],'))
pika.singleton_class.send(:remove_method, :shiny?)
check("the party leaves out nothing but empty slots, and eggs are the tracker's to skip",
      DraftGame.party == [rat, arat, pika, egg] && DraftGame.egg?(egg))
check("badges, name, ID and the trainer card", DraftGame.badges == [0, 2] && DraftGame.badge_count == 2 &&
      DraftGame.trainer_name == 'Aby' && DraftGame.player_id == 0x1234ABCD &&
      DraftGame.card.slice('id', 'money', 'owned', 'seen') == { 'id' => 0xABCD, 'money' => 5000, 'owned' => 40, 'seen' => 90 })
check("Tectonic has no other character to play", !DraftGame.other_character?)

# ---- battle blocking ----
$said = []
def pbMessage(text) $said << text end
Scene = Struct.new(:said) { def pbDisplay(t) said << t end }
class PokeBattle_Battle
  attr_reader :decision, :seen
  def initialize(party1) @party1 = party1 end
  def pbParty(_idx) @party1 end
  def pbStartBattle
    @seen = @party1.map { |p| p.able? }   # what the battle sees as able
    @decision = 1
  end
  def pbCanSwitchLax?(_b, _i, _scene = nil) :base end
end
DraftHook.install

R.bits = roster([21, 23])   # Rattata's family: both of the game's species
battle = PokeBattle_Battle.new($Trainer.party + [Pokemon.new(:PIKACHU)])   # a partner's Pikachu too
check("a battle starts with the undrafted Pikachu unable to fight, the partner's untouched",
      battle.pbStartBattle == 1 && battle.seen == [true, true, false, false, true])
check("and the mark comes off when it ends, leaving nothing in the save",
      pika.able? && !pika.instance_variable_defined?(:@draft_blocked))
scene = Scene.new([])
pika.draft_blocked = true
check("switching to a marked Pokemon says it isn't responding",
      battle.pbCanSwitchLax?(0, 2, scene) == false && scene.said == ["Pikachu isn't responding!"] &&
      battle.pbCanSwitchLax?(0, 0, scene) == :base && battle.pbCanSwitchLax?(0, -1) == :base)
R.unblock([pika])

R.bits = roster([31])   # only Raichu: nobody in the party
lost = PokeBattle_Battle.new($Trainer.party)
check("with no drafted Pokemon able to fight, the battle is lost at once",
      lost.pbStartBattle == 2 && lost.decision == 2 && lost.seen.nil? && $said.last.include?('no drafted') &&
      $Trainer.party.none? { |p| p.instance_variable_defined?(:@draft_blocked) })

R.bits = roster([])
check("an empty roster blocks nothing", PokeBattle_Battle.new($Trainer.party).tap(&:pbStartBattle).seen == [true, true, true, false])

# A draft requiring a newer connector, past its hour (core/update.rb): every Pokemon of the player's kept out
was = DraftGame.method(:connector_version)
DraftGame.define_singleton_method(:connector_version) { '1.11.0' }
DraftUpdate.need = ['1.12.0', 0]
$said.clear
check("an out-of-date connector past its hour loses the battle at once, saying why",
      PokeBattle_Battle.new($Trainer.party).pbStartBattle == 2 && $said.last.to_s.include?('1.12.0'))
DraftUpdate.need = nil
DraftGame.define_singleton_method(:connector_version, was)

R.bits = roster([21])
rental = Pokemon.new(:PIKACHU)
data = Object.new.tap { |d| d.instance_variable_set(:@oldParty, $Trainer.party); d.define_singleton_method(:inProgress) { true } }
$PokemonGlobal.challenge = Object.new.tap { |c| c.instance_variable_set(:@bc, data) }
real = $Trainer.party
$Trainer.party = [rental]
check("a challenge's rentals are lent, not the player's: never blocked",
      PokeBattle_Battle.new([rental]).tap(&:pbStartBattle).seen == [true])
$Trainer.party = real
check("a challenge fought with the player's own party (the Battle Monument) still blocks",
      PokeBattle_Battle.new(real).tap(&:pbStartBattle).seen == [true, false, false, false])
$PokemonGlobal.challenge = nil

class PokeBattle_CableClub < PokeBattle_Battle; end
DraftHook.install
R.bits = roster([21])
check("a Cable Club link battle blocks nothing (both games must play it the same)",
      PokeBattle_CableClub.new(real).tap(&:pbStartBattle).seen == [true, true, true, false])

# ---- marks ----
$drawn = []
def pbDrawImagePositions(bitmap, spots) spots.each { |s| $drawn << [bitmap, *s[0, 3]] } end
Bmp = Struct.new(:width, :height)
class IconPic
  attr_reader :bitmap, :disposed
  def initialize(copied = false) @bitmap, @copied = Bmp.new(128, 64), copied end
  def copy; IconPic.new(true); end
  def copied?; @copied; end
  def dispose; @disposed = true; end
end
Rect = Struct.new(:x, :y, :width, :height) unless defined?(Rect)
class PokemonBoxIcon
  attr_reader :bitmap
  attr_accessor :src_rect
  def initialize(pokemon) @pokemon = pokemon; refresh end
  # Like a sprite's: a new bitmap shows all of it.
  def bitmap=(b) @bitmap = b; @src_rect = Rect.new(0, 0, b.width, b.height) end
  def refresh
    @_iconbitmap = IconPic.new
    self.bitmap = @_iconbitmap.bitmap
    self.src_rect = Rect.new(0, 0, 64, 64)   # the game shows one 64x64 frame
  end
  def pic; @_iconbitmap; end
end
DraftHook.install
$shared = []
class IconPic
  alias_method :plain_init, :initialize
  def initialize(copied = false) plain_init(copied); $shared << self unless copied end
end
R.bits = roster([21, 23, 31])
check("a save that never picked a choice shows Both", DraftMarks.style == :both)
DraftMarks.style = :checks   # the checks below are Checks'; Red X, Both and Hide come after
icons = ->(mon) { $drawn.clear; [PokemonBoxIcon.new(mon), $drawn.dup] }
icon, drawn = icons.(rat)
check("a drafted Pokemon's box icon gets its own copy of the picture, stamped on both frames",
      icon.pic.copied? && icon.bitmap.equal?(icon.pic.bitmap) && $shared.last.disposed &&
      drawn == [[icon.bitmap, DraftMarks::BADGE, 42, 44], [icon.bitmap, DraftMarks::BADGE, 106, 44]] &&
      icon.src_rect.to_a == [0, 0, 64, 64])
icon, drawn = icons.(pika)
check("an undrafted one keeps the game's shared picture, unmarked", !icon.pic.copied? && drawn.empty?)
check("boxed Pokemon are the player's; eggs and other people's Pokemon never are",
      icons.(boxed)[1].size == 2 && icons.(egg)[1].empty? && icons.(Pokemon.new(:RATTATA))[1].empty?)

class PokemonSummary_Scene
  def initialize(pokemon) @pokemon, @sprites = pokemon, { 'overlay' => Struct.new(:bitmap).new(:page) } end
  def drawPage(_page) $drawn << :base end
end
DraftHook.install
$drawn.clear
PokemonSummary_Scene.new(rat).drawPage(1)
check("the summary draws the badge under the shiny star", $drawn == [:base, [:page, DraftMarks::BADGE, 4, 158]])
$PokemonGlobal.draft_checks_hidden = true
check("hidden checks draw no badge", icons.(rat)[1].empty? && ($drawn.clear; PokemonSummary_Scene.new(rat).drawPage(1); $drawn == [:base]))
$PokemonGlobal.draft_checks_hidden = nil
$PokemonGlobal.draft_marks_style = :crosses
icon, drawn = icons.(pika)
check("Red X: an undrafted Pokemon of the player's gets the red X on its own copy of the icon, and in the summary",
      icon.pic.copied? && drawn == [[icon.bitmap, DraftMarks::CROSS, 42, 44], [icon.bitmap, DraftMarks::CROSS, 106, 44]] &&
      ($drawn.clear; PokemonSummary_Scene.new(pika).drawPage(1); $drawn == [:base, [:page, DraftMarks::CROSS, 4, 158]]))
check("Red X: drafted ones, eggs and other people's Pokemon get nothing, and keep the shared picture",
      !icons.(rat)[0].pic.copied? && icons.(egg)[1].empty? && icons.(Pokemon.new(:PIKACHU))[1].empty?)
$PokemonGlobal.draft_marks_style = :both
check("Both: the gold check on drafted Pokemon and the red X on undrafted ones",
      icons.(rat)[1].map { |d| d[1] } == [DraftMarks::BADGE] * 2 && icons.(pika)[1].map { |d| d[1] } == [DraftMarks::CROSS] * 2 &&
      icons.(egg)[1].empty?)
$PokemonGlobal.draft_marks_style = :checks

Battle = Struct.new(:trainer, :boss) do
  def trainerBattle?; trainer; end
  def bossBattle?; boss; end
end
Battler = Struct.new(:pokemon, :battle, :displaySpecies, :level, :foe, :displayForm) { def opposes?(_i = 0) foe end }
class PokemonDataBox
  attr_accessor :bitmap
  def initialize(battler) @battler, @spriteBaseX, @bitmap = battler, 16, :box end
  def refresh; $drawn << :base; end
end
DraftHook.install
box = ->(battler) { $drawn.clear; PokemonDataBox.new(battler).refresh; $drawn.dup }
wild = Battle.new(false, false)
check("a wild drafted foe gets the badge right after its level's digits",
      box.(Battler.new(rat, wild, :RATTATA, 7, true)) == [:base, [:box, DraftMarks::BADGE, 16 + 162 + 16 + 2, 16]] &&
      box.(Battler.new(rat, wild, :RATTATA, 100, true))[1][2] == 16 + 162 + 48 + 2)
check("it goes by the species shown (an Illusion's disguise)", box.(Battler.new(rat, wild, :PIKACHU, 7, true)) == [:base])
check("nothing in a trainer or Avatar battle, on the player's side, or for an undrafted foe",
      box.(Battler.new(rat, Battle.new(true, false), :RATTATA, 7, true)) == [:base] &&
      box.(Battler.new(rat, Battle.new(false, true), :RATTATA, 7, true)) == [:base] &&
      box.(Battler.new(rat, wild, :RATTATA, 7, false)) == [:base] &&
      box.(Battler.new(pika, wild, :PIKACHU, 7, true)) == [:base])
$PokemonGlobal.draft_checks_hidden = true
check("Hide leaves the battle mark as it was", box.(Battler.new(rat, wild, :RATTATA, 7, true)).size == 2)
DraftMarks.style = :crosses
check("Red X: an undrafted wild foe gets the red X after its level; a drafted one, or a trainer's, nothing",
      box.(Battler.new(pika, wild, :PIKACHU, 7, true)) == [:base, [:box, DraftMarks::CROSS, 16 + 162 + 16 + 2, 16]] &&
      box.(Battler.new(rat, wild, :RATTATA, 7, true)) == [:base] &&
      box.(Battler.new(pika, Battle.new(true, false), :PIKACHU, 7, true)) == [:base])
DraftMarks.style = :both
check("Both: the gold check after a drafted foe's level, the red X after an undrafted one's",
      box.(Battler.new(rat, wild, :RATTATA, 7, true))[1][1] == DraftMarks::BADGE &&
      box.(Battler.new(pika, wild, :PIKACHU, 7, true))[1][1] == DraftMarks::CROSS)
R.forms = R.parse_forms("draft-forms v1 #{DraftGame.species_number(:RATTATA)}:1")   # that form is another family's
check("a form of another family gets the red X; the trainer's own form of the species the check",
      box.(Battler.new(rat, wild, :RATTATA, 7, true, 1))[1][1] == DraftMarks::CROSS &&
      box.(Battler.new(rat, wild, :RATTATA, 7, true, 0))[1][1] == DraftMarks::BADGE)
R.forms = {}
DraftMarks.style = :checks

class EnumOption
  attr_reader :name, :values, :get, :set
  def initialize(name, _help, values, get, set) @name, @values, @get, @set = name, values, get, set end
end
class PokemonOption_Scene_UserInterface
  def pbAddOnOptions(options) options.concat([:screen_size]) end
end
DraftHook.install
opts = PokemonOption_Scene_UserInterface.new.pbAddOnOptions([])
draft = opts.last
check("Options > User Interface has Draft Checks after the game's own", opts.first == :screen_size &&
      draft.name == 'Draft Checks' && draft.values == ['Checks', 'Red X', 'Both', 'Hide'] && draft.get.call == 0)
draft.set.call(1)
check("Red X saves it with the game", $PokemonGlobal.draft_marks_style == :crosses && DraftMarks.style == :crosses &&
      draft.get.call == 1)
draft.set.call(2)
check("Both saves it with the game", $PokemonGlobal.draft_marks_style == :both && DraftMarks.style == :both &&
      draft.get.call == 2)
draft.set.call(3)
check("Hide saves it in the older save field", $PokemonGlobal.draft_checks_hidden == true &&
      DraftMarks.style == :hidden && draft.get.call == 3)
draft.set.call(0)
R.bits = roster([])
check("without a draft in force the option isn't there",
      PokemonOption_Scene_UserInterface.new.pbAddOnOptions([]) == [:screen_size])

# Saving claims the link (Game.save: the save screen, the autosave every 40 steps and the Battle Frontier all use it).
module Game
  def self.save(save_file = 'Game.rxdata', safe: false) $save_works end
end
DraftHook.install
check_save_claims("A Tectonic save") { |works| $save_works = works; Game.save(safe: true) }

# Beating the Champion: Tectonic keeps Essentials' Hall of Fame count.
saved_global = $PokemonGlobal
$PokemonGlobal = nil
check("no Champion mark without a save loaded", DraftGame.champion? == false)
$PokemonGlobal = Struct.new(:hallOfFameLastNumber).new(0)
check("none before the Hall of Fame", DraftGame.champion? == false)
$PokemonGlobal.hallOfFameLastNumber = 2
check("and one after it", DraftGame.champion? == true)
$PokemonGlobal = saved_global

# What the player can teach (spec section 2's `learn`): the move of each TM and HM in the bag, by GameData's names.
module GameData
  class Item
    MACHINES = { TM13: :IRONTAIL, HM03: :SURF }.freeze
    def self.try_get(sym) Struct.new(:is_machine?, :move).new(MACHINES.key?(sym), MACHINES[sym]) end
  end
  class Move
    def self.try_get(sym) { IRONTAIL: Struct.new(:name).new('Iron Tail') }[sym] end
  end
end
$PokemonBag = Struct.new(:pockets).new([nil, [[:POTION, 3]], [[:TM13, 1], [:HM03, 1], [:TM13, 0]]])
check("Tectonic: the TMs and HMs held, by the game's move names (its key where it has none)",
      DraftGame.learnable == { 'tms' => %w[Iron\ Tail SURF] }, DraftGame.learnable.inspect)
