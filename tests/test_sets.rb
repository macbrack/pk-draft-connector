# Every Pokemon's set in the post (core/tracker.rb `set_of`, `learnable`), on Reborn's build: boxed Pokemon carry who
# they are and their set as the party's do, read once and kept while the Pokemon stays the same, and the post says
# what the player can teach now (their TMs, unlocked tutors and whether the relearner teaches egg moves).
require_relative 'support/reborn'
require 'json'

T = DraftTracker

# Scripts/Pokemon.rb's fields, counting how often the game is asked for a Pokemon's detail.
class SetMon
  attr_accessor :species, :form, :level, :dexnum, :item, :moves, :ability, :nature, :iv, :ev, :personalID, :ot,
                :trainerID, :exp
  def initialize(dex, species, pid, moves)
    @dexnum, @species, @form, @level, @personalID, @moves = dex, species, 0, 30, pid, moves
    @item, @ability, @nature, @iv, @ev, @exp = nil, :STATIC, :TIMID, [31] * 6, [0] * 6, 1000
  end
  def isEgg?; false; end
  def name; @species.to_s; end
  def totalhp; 80; end
end
Box = Struct.new(:pokemon) { def name; ''; end }
$Trainer = Struct.new(:name, :party, :id, :badges, :numbadges, :tutorlist).new('Aby', [], 1, [], 0, [:DRAINPUNCH, 7])
pika = SetMon.new(25, :PIKACHU, 7, %i[THUNDERBOLT QUICKATTACK])
$PokemonStorage = Struct.new(:boxes).new([Box.new([nil, pika])])
def getMoveName(m) { THUNDERBOLT: 'Thunderbolt', QUICKATTACK: 'Quick Attack', SURF: 'Surf', DRAINPUNCH: 'Drain Punch',
                     IRONTAIL: 'Iron Tail' }[m] end
def getAbilityName(a) a.to_s.capitalize end
def getItemName(i) i.to_s end
def pbIsTM?(item) %i[TM13 HM03].include?(item) end
def pbGetTM(item) { TM13: :IRONTAIL, HM03: :SURF }[item] end
$PokemonBag = Struct.new(:pockets).new([nil, %i[POTION], [], [], %i[TM13 HM03]])
$game_switches = {}

reads = 0
DraftGame.singleton_class.alias_method(:counted_detail, :mon_detail)
DraftGame.define_singleton_method(:mon_detail) { |p| reads += 1; counted_detail(p) }

mons = T.collect
boxed = mons[1][0]
check("a boxed Pokemon carries who it is and its set, beside its box and slot",
      boxed[6].slice('b', 'p', 'pid', 'moves', 'ability', 'nature') ==
        { 'b' => 0, 'p' => 1, 'pid' => 7, 'moves' => ['Thunderbolt', 'Quick Attack'], 'ability' => 'Static',
          'nature' => 'TIMID' }, boxed.inspect)
post = JSON.parse(T.payload({ 'code' => 'c0de' }, mons, nil))
check("and the post sends it", post['boxes'][0].values_at('b', 'pid', 'moves') == [0, 7, ['Thunderbolt', 'Quick Attack']],
      post['boxes'].inspect)
check("what the player can teach: their TMs and HMs and the tutors unlocked, by name (a tutor kept by number left out)",
      post['learn'] == { 'tms' => ['Iron Tail', 'Surf'], 'tutors' => ['Drain Punch'] }, post['learn'].inspect)

3.times { T.collect }
check("a Pokemon that stays the same is read in detail once", reads == 1, reads.to_s)
pika.moves = %i[THUNDERBOLT SURF]
check("a new move reads it again", T.collect[1][0][6]['moves'] == %w[Thunderbolt Surf] && reads == 2, reads.to_s)
pika.ability = :LIGHTNINGROD
check("so does a new ability, which play's digest leaves out", T.collect[1][0][6]['ability'] == 'Lightningrod' && reads == 3)
fps = [T.collect.hash, T.collect.hash]
check("an unchanged PC keeps the post's fingerprint", fps.uniq.length == 1)
pika.item = :LIFEORB
check("a held item given in the box changes it, so the bot hears of it", T.collect.hash != fps[0])

$game_switches[3085] = true
check("Reborn's eggmoves code (switch 3085) says the relearner teaches egg moves", T.collect[7]['eggs'] == true)

gone = pika
$PokemonStorage.boxes[0].pokemon[1] = nil
T.collect
check("a Pokemon no longer held isn't kept", !T.instance_variable_get(:@sets).key?(gone))

DraftGame.define_singleton_method(:learnable) { raise 'boom' }
check("a game that can't say what it teaches sends no `learn`, and the post stays valid",
      !JSON.parse(T.payload({ 'code' => 'c0de' }, T.collect, nil)).key?('learn'))
