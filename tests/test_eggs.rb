# Draft eggs on Reborn (core/eggs.rb, games/reborn/eggs.rb): AllGen's choosemegg list marks the choices the player
# drafted and starts on their egg pick; with the draft's `hatch`, an egg the game would roll gives the egg pick. Only
# from a line the link's code signs. Stand-ins below follow patch/Mods/PBStuff.rb, AllGen Reborn.rb (mEggPicker),
# Scripts/Messages.rb (Kernel.pbMessage), SW Subclasses.rb (Window_CommandPokemon) and Interpreter.rb.
require_relative 'support/reborn'
require 'openssl'

E = DraftEggs
LINK = { 'url' => 'https://bot.example', 'code' => 's3cret', 'trainer' => 'Aby' }.freeze
def signed(line, code = LINK['code']) = "#{line} #{OpenSSL::HMAC.hexdigest('SHA256', code, line)}"
def roster_text(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  DraftRoster::PREFIX + [bits.pack('C*')].pack('m0').tr('+/', '-_')
end

module PBStuff
  MEGG_POOLS = {
    jasper: { var: 228, choices: [[0, 'Azurill', :AZURILL], [6, 'Gastly', :GASTLY], [8, 'Vulpix (Alolan)', :VULPIX, 1],
                                  [13, 'Vulpix', :VULPIX]] },
    onyx: { var: 229, choices: [[2, 'Seel', :SEEL], [5, 'Clamperl (Scale)', :CLAMPERL], [7, 'Clamperl (Tooth)', :CLAMPERL]] }
  }.freeze
end
DEX = { AZURILL: 298, GASTLY: 92, VULPIX: 37, SEEL: 86, CLAMPERL: 366 }.freeze
$cache = Object.new
def $cache.pkmn = self
def $cache.[](species, _form = 0) = Struct.new(:dexnum).new(DEX[species])
$game_variables = Hash.new(-1)
$game_variables[228] = 17   # the roll the save began with

$shown = []   # [commands, defaultCmd] of each list shown
$answer = 0   # the index the player picks
module Kernel
  def self.pbMessage(message, commands = nil, cmdIfCancel = 0, skin = nil, defaultCmd = 0, tts: true, &block)
    $shown << [commands, defaultCmd]
    $answer
  end
end
def mEggPicker(megg_id, prompt = 'Choose your Egg:')
  megg_pool = PBStuff::MEGG_POOLS[megg_id]
  choices = megg_pool[:choices]
  chosen = Kernel.pbMessage(prompt, choices.map { |entry| entry[1] }, 0, nil)
  $game_variables[megg_pool[:var]] = choices[chosen][0]
end

Rect = Struct.new(:x, :y, :width, :height)
$drawn = []
def pbDrawImagePositions(bitmap, spots) = $drawn.concat(spots.map { |s| [bitmap, *s[0, 3]] })
class Window_CommandPokemon
  attr_reader :commands, :contents
  def initialize(commands) = (@commands, @contents = commands, :contents)
  def drawItem(index, count, rect) = :drawn
end
Command = Struct.new(:code, :parameters)
class Interpreter
  attr_reader :list
  def setup(list, event_id, map_id = nil) = (@list = list)
end
DraftHook.install

DraftTracker.define_singleton_method(:link) { LINK }
DraftGame.define_singleton_method(:other_character?) { false }
DraftRoster.roster_id = DraftRoster.key(LINK)
DraftRoster.bits = DraftRoster.parse(roster_text([37, 92, 366]))   # Vulpix (Alolan, the egg pick), Gastly, Clamperl
DraftRoster.forms = DraftRoster.parse_forms('draft-forms v1 37:0')   # regional forms drafted apart: Vulpix is another's
$PokemonGlobal = nil

E.read(LINK, [roster_text([37]), 'draft-eggs v1 hatch 37:1 ' + '0' * 64, signed('draft-eggs v1 hatch 86:0', 'another code')].join("\n"))
check("a line the link's code doesn't sign is no line", E.picks.empty? && !E.hatch?)
E.read(LINK, [roster_text([37]), signed('draft-eggs v1 mark 37:1,366:0')].join("\n"))
check("a signed line gives the egg picks in draft order", E.picks == [[37, 1], [366, 0]] && !E.hatch?)
embed = %({"id":"5","content":"#{roster_text([37])}","embeds":[{"description":"#{signed('draft-eggs v1 hatch 37:1')}"}]})
E.read(LINK, embed)
check("and as a roster message's embed, with hatch", E.picks == [[37, 1]] && E.hatch?)

# The choosemegg list
E.read(LINK, signed('draft-eggs v1 mark 37:1'))
$answer = 1
mEggPicker(:jasper)
names, start = $shown.last
check("the list starts on the egg pick, not the other Vulpix", start == 2, start.inspect)
check("drafted choices get room for their check, the rest show as the game names them",
      names[0] == 'Azurill' && names[1].start_with?('Gastly ') && names[2].start_with?('Vulpix (Alolan) ') && names[3] == 'Vulpix')
check("the player's choice is the game's, as always", $game_variables[228] == 6)
check("no list is marked once it's gone", E.picker.nil?)
E.choosing(names.map { |n| n.rstrip }, E.choices_of(PBStuff::MEGG_POOLS[:jasper])) do
  w = Window_CommandPokemon.new(E.picker[:shown])
  4.times { |i| w.drawItem(i, 4, Rect.new(16, i * 32, 200, 32)) }
  Window_CommandPokemon.new(%w[Yes No]).drawItem(0, 2, Rect.new(0, 0, 80, 32))   # another list meanwhile
end
check("the check is drawn at the right end of each drafted row, in that list only",
      $drawn.map { |_, pic, x, y| [pic, x, y] } == [[DraftMarks::BADGE, 16 + 200 - 14 - E::MARK_GAP, 41], [DraftMarks::BADGE, 16 + 200 - 14 - E::MARK_GAP, 73]],
      $drawn.inspect)
$drawn.clear
Window_CommandPokemon.new(%w[Gastly]).drawItem(0, 1, Rect.new(0, 0, 80, 32))
check("and never outside the egg list", $drawn.empty?)

$PokemonGlobal = Struct.new(:draft_checks_hidden, :draft_marks_style).new(true, nil)
mEggPicker(:jasper)
check("Hide shows no checks, but still starts on the egg pick", $shown.last == [names.map(&:rstrip), 2])
$PokemonGlobal.draft_checks_hidden = false
$PokemonGlobal.draft_marks_style = :crosses
mEggPicker(:jasper)
check("nor does Red X, the player's choice of no gold checks", $shown.last == [names.map(&:rstrip), 2])
$PokemonGlobal.draft_marks_style = :checks
mEggPicker(:jasper)
check("Checks shows them", $shown.last[0] == names)
$PokemonGlobal = nil

# The guarantee: the egg's event starts with the egg pick in the variable it reads
event = [Command.new(101, ['An Egg seems to have been abandoned here.']), Command.new(111, [0, 3084, 0]),
         Command.new(355, ['mEggPicker(:jasper, _INTL("Choose your Egg:"))']), Command.new(355, ['case $game_variables[228]'])]
$game_variables[228] = 17
Interpreter.new.setup(event, 14)
check("with mark, the game's roll stands", $game_variables[228] == 17)
E.read(LINK, signed('draft-eggs v1 hatch 366:0,37:1'))
Interpreter.new.setup(event, 14)
check("with hatch, the event finds the egg pick in its variable", $game_variables[228] == 8, $game_variables[228].inspect)
onyx = [Command.new(355, ['mEggPicker(:onyx, _INTL("Choose your Egg:"))'])]
Interpreter.new.setup(onyx, 7)
check("Clamperl, which the egg hatches two ways, gets the first", $game_variables[229] == 5)
$game_variables[228] = 17
Interpreter.new.setup([Command.new(101, ['Hello!'])], 3)
check("another event changes nothing", $game_variables[228] == 17)
E.read(LINK, signed('draft-eggs v1 hatch 86:0'))
Interpreter.new.setup(event, 14)
check("an egg that offers none of the egg picks keeps its roll", $game_variables[228] == 17)
E.read(LINK, signed('draft-eggs v1 hatch 37:1'))
DraftRoster.roster_id = 'another roster'
Interpreter.new.setup(event, 14)
check("a line read for another link does nothing", $game_variables[228] == 17)
DraftRoster.roster_id = DraftRoster.key(LINK)
E.read(LINK, roster_text([37]))
Interpreter.new.setup(event, 14)
check("a roster without the line gives nothing", $game_variables[228] == 17 && E.picks.empty?)

# Kept on disk with its roster: a game started again offline still gives the egg pick
E.read(LINK, [roster_text([37]), signed('draft-eggs v1 hatch 37:1')].join("\n"))
E.instance_variable_set(:@picks, [])
E.instance_variable_set(:@hatch, false)
E.load(LINK)
$game_variables[228] = 17
Interpreter.new.setup(event, 14)
check("a game started again with no network still has the egg pick from disk", $game_variables[228] == 8)
check("only for its own link", (E.load(LINK.merge('code' => 'new code', 'url' => 'https://bot.example/x')); E.picks.empty?))
File.write(E::CACHE_FILE, File.read(E::CACHE_FILE).sub('hatch 37:1', 'hatch 86:0'))
E.load(LINK)
check("a line edited on disk is no line", E.picks.empty? && !E.hatch?)
E.read(LINK, roster_text([37]))
E.load(LINK)
check("a roster without the line drops the kept one", E.picks.empty?)
