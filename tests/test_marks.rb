# Draft marks (games/rejuvenation/marks.rb): a badge on the player's own drafted Pokemon in the PC boxes and the
# summary screen, and a "DRAFTED" banner on Pokemon the player can catch (or snag) whose family is drafted. Nothing without a draft.
# The PC box menu's Draft Marks picks Checks, Red X (the other way round: a red X and UNDRAFTED) or Hide per save.
require_relative 'support/rejuvenation'

check("the marks and banners are built into patch/Graphics, where the marks look for them",
      %w[badge cross banner banner_undrafted].all? { |f| File.exist?(File.join(REJUV_DIR, 'patch', "#{DraftMarks::BADGE.sub('badge', f)}.png")) })

R = DraftRoster
def roster(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  bits.pack('C*')
end

# Stand-ins for the base game (Scripts/Sprite.rb, Storage.rb, Summary.rb, Rejuv/Battle/Battle_Scene.rb).
AURA_SPRITE_OFFSET = 8
$drawn = []
def pbDrawImagePositions(bitmap, spots) spots.each { |s| $drawn << [bitmap, *s[0, 3]] } end
Bmp = Struct.new(:width, :height)
Mon = Struct.new(:dexnum, :egg, :form) { def isEgg?; egg; end }
Storage = Struct.new(:mons) { def contains?(p) mons.any? { |m| m == p } end }

class PokemonBoxIcon
  attr_accessor :bitmap
  def initialize(pokemon, viewport = nil) @bitmap = pokemon ? Bmp.new(144, 72) : nil end
end
DraftHook.install
class PokemonSummaryScene
  def initialize(pokemon) @pokemon = pokemon end
  def pbAddStatus(imagepos) imagepos.push(:status) end
end
DraftHook.install
# The battle's own catch rule (Battle_Modules.rb, PokeBattle_BattleCommon#pbCanCatch?), cut to what matters here.
Battle = Struct.new(:wild, :snag) do
  def pbIsOpposing?(index) index.odd? end
  def pbCanCatch?(t)
    return false if t.issosmon || (t.isbossmon && (!wild || !t.capturable || t.shieldCount > 0))
    wild ? true : (snag && t.isShadow?)
  end
end
WILD = Battle.new(true, false)
Battler = Struct.new(:pokemon, :battle, :index, :isbossmon, :issosmon, :capturable, :shieldCount, :shadow, :effects) do
  def isShadow?; shadow; end
end
class PokemonDataBox
  attr_accessor :bitmap
  def initialize(battler, double) @battler, @doublebattle, @spritebaseX, @bitmap = battler, double, 16, :box end
  def refresh(loopstop = false) $drawn << :base end
end
DraftHook.install

class BossPokemonDataBox
  attr_accessor :bitmap
  def initialize(battler) @battler, @bitmap = battler, :bossbar end
  def refresh() $drawn << :base end
end
DraftHook.install

pika, rat, egg_pika, boxed, stranger = Mon.new(25), Mon.new(19), Mon.new(25, true), Mon.new(26), Mon.new(25)
$Trainer = Struct.new(:name, :party, :id).new("Aby", [pika, rat, egg_pika], 1)
$PokemonStorage = Storage.new([boxed])
$game_switches = {}
badges = ->(mon) { $drawn.clear; PokemonBoxIcon.new(mon); $drawn.dup }
summary = ->(mon) { s = []; PokemonSummaryScene.new(mon).pbAddStatus(s); s }
banner = ->(battler, double = false) { $drawn.clear; PokemonDataBox.new(battler, double).refresh; $drawn - [:base] }
boss_banner = ->(battler) { $drawn.clear; BossPokemonDataBox.new(battler).refresh; $drawn - [:base] }
foe = ->(mon, battle: WILD, index: 1, **o) do
  Battler.new(mon, battle, index, o[:boss], o[:sos], o[:capturable], o[:shields] || 0, o[:shadow], o[:effects] || {})
end
wild = ->(mon, **o) { foe.(mon, **o) }

[[nil, "no roster"], [roster([]), "an empty roster (no picks yet)"]].each do |bits, what|
  R.bits = bits
  check("#{what}: no marks anywhere",
         badges.(pika).empty? && summary.(pika) == [:status] && banner.(wild.(pika)).empty?)
end

R.bits = roster([25, 26])
class PokemonGlobalMetadata; end
$PokemonGlobal = PokemonGlobalMetadata.new
check("a save that never picked a choice shows Both: the check on drafted ones, the red X on the rest",
       DraftMarks.style == :both && badges.(pika).map { |_, f, _, _| f } == [DraftMarks::BADGE] * 2 &&
       badges.(rat).map { |_, f, _, _| f } == [DraftMarks::CROSS] * 2)
DraftMarks.style = :checks   # the checks below are Checks'; Red X, Both and Hide come after
icon = badges.(pika)
check("a drafted party Pokemon's box icon gets the badge on both animation frames, bottom right of each",
       icon.map { |_, f, x, y| [f, x, y] } == [[DraftMarks::BADGE, 46, 48], [DraftMarks::BADGE, 118, 48]], icon.inspect)
check("a drafted Pokemon in the PC gets it too", badges.(boxed).size == 2)
check("undrafted, egg and empty-slot icons get none",
       badges.(rat).empty? && badges.(egg_pika).empty? && badges.(nil).empty?)
check("a drafted species that isn't the player's (shown in someone else's summary) gets none",
       badges.(stranger).empty? && summary.(stranger) == [:status])
check("the summary adds the badge after the status icons, under the shiny star, only for drafted ones",
       summary.(pika) == [:status, [DraftMarks::BADGE, 4, 158, 0, 0, -1, -1]] && summary.(rat) == [:status] &&
       summary.(egg_pika) == [:status])

$game_switches[:NotPlayerCharacter] = true
check("nothing is marked while the player is another character",
       badges.(pika).empty? && summary.(pika) == [:status] && banner.(wild.(pika)).empty?)
$game_switches[:NotPlayerCharacter] = false

$Trainer.party = [Mon.new(25), Mon.new(26)]   # a lent team in the party while the player's own is parked
$game_variables = { TempPartyStorage: [pika, rat] }
check("a lent team's Pokemon aren't the player's: no badge", badges.($Trainer.party[0]).empty?)
$game_variables = nil
$Trainer.party = [pika, rat, egg_pika]

check("a catchable wild drafted Pokemon gets the banner under the HP bar (single battle)",
       banner.(wild.(pika)) == [[:box, DraftMarks::BANNER, 18, 74]], banner.(wild.(pika)).inspect)
check("in a double battle it sits under the smaller box's bar",
       banner.(wild.(pika), true) == [[:box, DraftMarks::BANNER, 26, 50]], banner.(wild.(pika), true).inspect)
check("no banner on an undrafted wild Pokemon", banner.(wild.(rat)).empty?)
check("no banner on the player's own Pokemon in a wild battle", banner.(wild.(pika, index: 0)).empty?)
trainer, snagging = Battle.new(false, false), Battle.new(false, true)
check("no banner on a trainer's Pokemon, Shadow or not, without the Snag Machine",
       banner.(foe.(pika, battle: trainer)).empty? && banner.(foe.(pika, battle: trainer, shadow: true)).empty?)
check("with the Snag Machine, a trainer's drafted Shadow Pokemon gets the banner; a normal one doesn't",
       banner.(foe.(pika, battle: snagging, shadow: true)).size == 1 && banner.(foe.(pika, battle: snagging)).empty?)
check("an undrafted Shadow Pokemon gets none", banner.(foe.(rat, battle: snagging, shadow: true)).empty?)
check("no banner on a boss or its helper that can't be caught",
       banner.(wild.(pika, boss: true)).empty? && banner.(wild.(pika, sos: true)).empty?)
check("a boss meant to be caught gets it on its own bar, under the HP bar and clear of the shield gauge",
       boss_banner.(wild.(pika, boss: true, capturable: true)) == [[:bossbar, DraftMarks::BANNER, 128, 57]])
check("a boss that can't be caught, or isn't drafted, gets none on its bar",
       boss_banner.(wild.(pika, boss: true)).empty? && boss_banner.(wild.(rat, boss: true, capturable: true)).empty?)
check("a catchable boss gets it once its shields are down, when the game lets a ball through",
       boss_banner.(wild.(pika, boss: true, capturable: true, shields: 2)).empty?)
disguise = foe.(rat)
check("Illusion: the banner follows the disguise the box shows, not the real species",
       banner.(wild.(pika, effects: { Illusion: disguise })).empty? &&
       banner.(wild.(rat, effects: { Illusion: foe.(pika) })).size == 1)
check("a databox with no Pokemon draws nothing extra", banner.(wild.(nil)).empty?)

# The PC box menu's Draft Marks command (Storage_Registry.rb's :box_commands_menu, built by
# PokemonStorageScreen#pbBoxCommands; the list is PokemonStorageScene#pbShowCommands, -1 for B).
$PokemonGlobal = PokemonGlobalMetadata.new
BoxScreen = Struct.new(:held, :said, :scene) do
  def pbHeldPokemon; held; end
  def pbDisplay(msg) said << msg end
end
BoxScene = Struct.new(:redraws, :answer, :asked) do
  def pbHardRefresh; self.redraws += 1 end
  def pbShowCommands(msg, commands, index = 0) self.asked = [msg, commands, index]; answer end
end
box_menu = ->(screen) { MenuHandlers.build(:box_commands_menu, screen, 0) }
pick = ->(screen, answer) do
  screen.scene.answer = answer
  names, _, acts = box_menu.(screen)
  acts[names.index("Draft Marks")].call(screen, 0)
end
screen = BoxScreen.new(nil, [], BoxScene.new(0))

check("a save from before the choice (nothing stored) shows Both; the box menu has Draft Marks",
       DraftMarks.style == :both && badges.(pika).size == 2 && badges.(rat).size == 2 &&
       box_menu.(screen)[0] == ["Draft Marks"])
pick.(screen, 1)
check("Draft Marks lists Checks, Red X, Both and Hide, the current one (Both) picked",
       screen.scene.asked[1] == ["Checks", "Red X", "Both", "Hide"] && screen.scene.asked[2] == 2)
check("Red X saves the choice and redraws the box",
       $PokemonGlobal.draft_marks_style == :crosses && DraftMarks.style == :crosses && screen.scene.redraws == 1)
check("Red X: the player's undrafted Pokemon get the red X on both frames and in the summary; drafted ones nothing",
       badges.(rat).map { |_, f, x, y| [f, x, y] } == [[DraftMarks::CROSS, 46, 48], [DraftMarks::CROSS, 118, 48]] &&
       summary.(rat) == [:status, [DraftMarks::CROSS, 4, 158, 0, 0, -1, -1]] &&
       badges.(pika).empty? && badges.(boxed).empty? && summary.(pika) == [:status])
check("Red X: eggs, empty slots and other people's Pokemon get nothing",
       badges.(Mon.new(19, true)).empty? && badges.(nil).empty? && badges.(Mon.new(19)).empty?)
check("Red X: an undrafted foe the player can catch gets the UNDRAFTED banner where DRAFTED goes; drafted ones none",
       banner.(wild.(rat)) == [[:box, DraftMarks::UNDRAFTED_BANNER, 18, 74]] && banner.(wild.(pika)).empty? &&
       boss_banner.(wild.(rat, boss: true, capturable: true)) == [[:bossbar, DraftMarks::UNDRAFTED_BANNER, 128, 57]])
check("Red X: still nothing on a foe that can't be caught or the player's own side",
       banner.(foe.(rat, battle: trainer)).empty? && banner.(wild.(rat, index: 0)).empty?)
pick.(screen, 2)
check("Both: the gold check on drafted Pokemon and the red X on undrafted ones, in the PC, summary and battle",
       DraftMarks.style == :both && badges.(pika).map { |_, f, _, _| f } == [DraftMarks::BADGE] * 2 &&
       badges.(rat).map { |_, f, _, _| f } == [DraftMarks::CROSS] * 2 &&
       summary.(rat) == [:status, [DraftMarks::CROSS, 4, 158, 0, 0, -1, -1]] &&
       banner.(wild.(pika)) == [[:box, DraftMarks::BANNER, 18, 74]] &&
       banner.(wild.(rat)) == [[:box, DraftMarks::UNDRAFTED_BANNER, 18, 74]] && badges.(Mon.new(19, true)).empty?)
pick.(screen, 3)
check("Hide: no marks on box icons or the summary, and the menu shows it picked next time",
       $PokemonGlobal.draft_checks_hidden == true && badges.(pika).empty? && badges.(rat).empty? &&
       summary.(pika) == [:status] && (pick.(screen, -1); screen.scene.asked[2] == 3))
check("Hide leaves the battle banner as it always was", banner.(wild.(pika)) == [[:box, DraftMarks::BANNER, 18, 74]] &&
       banner.(wild.(rat)).empty?)
check("B (cancel) changes nothing and redraws nothing", DraftMarks.style == :hidden && screen.scene.redraws == 3)
pick.(screen, 0)
check("Checks brings the gold checks back",
       DraftMarks.style == :checks && badges.(pika).size == 2 && summary.(pika).size == 2 && badges.(rat).empty?)
holding = BoxScreen.new(pika, [], BoxScene.new(0))
pick.(holding, 1)
check("while a Pokemon is held, nothing changes (its icon couldn't be redrawn)",
       DraftMarks.style == :checks && holding.scene.redraws == 0 && holding.scene.asked.nil? && holding.said.size == 1)
R.bits = roster([])
check("no draft in force: the box menu has no draft command", box_menu.(screen)[0].empty?)
R.bits = roster([25, 26])
$PokemonGlobal = nil
check("no game loaded yet ($PokemonGlobal nil): Both", DraftMarks.style == :both)

check("draft marks never rescue (with $DEBUG on a raise is costly; databox refresh runs every HP animation frame)",
      !File.read(File.join(__dir__, '..', 'games', 'rejuvenation', 'marks.rb'), encoding: 'utf-8').match?(/\brescue\b/))

