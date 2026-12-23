# Knockouts in Tectonic (games/tectonic/kills.rb): statuses come through pbInflictStatus with whoever gave them, and
# their damage between moves follows the status's own animation (GameData::Status); a trapping move plays its own.
require_relative 'support/tectonic'

Mon = Struct.new(:species, :form, :level)
GARDEVOIR = Mon.new(:GARDEVOIR, 0, 40)
$Trainer = Struct.new(:name, :party, :id).new('Aby', [GARDEVOIR], 111)
$PokemonStorage = Struct.new(:boxes).new([])

class PokeBattle_Battler
  attr_accessor :index, :pokemon, :hp
  def initialize(battle, index, pokemon) @battle, @index, @pokemon, @hp = battle, index, pokemon, 100 end
  def pbReduceHP(amt, anim = true, registerDamage = true, anyAnim = true) @hp -= [amt, @hp].min end
  def pbFaint(showMessage = true) nil end
  def pbUseMove(choice, specialUsage = false) yield end
  def pbInflictStatus(newStatus, newStatusCount = 0, msg = nil, user = nil) @status = newStatus end
  def hasActiveAbility?(ability) false end
  def hasActiveItem?(item) false end
  def pbEffectsOnMakingHit(move, user, target) yield end
  def processEffectsEOR; yield; end
end

class PokeBattle_Battle
  attr_reader :opponent, :battlers
  def initialize; @opponent, @battlers = ['Trainer'], []; end
  def pbStartBattle; yield self; end
  def pbCommonAnimation(name, user = nil, targets = nil); end
  def pbOnActiveOne(battler) yield end
  def add(i, mon) @battlers[i] = PokeBattle_Battler.new(self, i, mon) end
  # pbEORStatusDamage → pbContinueStatus: the status's animation, then its damage.
  def dot(b, anim) pbCommonAnimation(anim, b); b.pbReduceHP(100); b.pbFaint end
end
DraftHook.install

b = PokeBattle_Battle.new
b.pbStartBattle do
  me, foe, foe2, foe3 = b.add(0, GARDEVOIR), b.add(1, Mon.new(:PIDGEY)), b.add(3, Mon.new(:RATTATA)), b.add(5, Mon.new(:ZUBAT))
  me.pbUseMove(nil) { foe.pbInflictStatus(:LEECHED, 0, nil, me) }
  b.dot(foe, 'LeechSeed')
  me.pbUseMove(nil) { foe2.pbInflictStatus(:FROSTBITE, 0, nil, me) }
  b.dot(foe2, 'Frozen')
  foe3.pbInflictStatus(:POISON)   # Toxic Spikes: no one's
  b.dot(foe3, 'Poison')
end
check('a leech or frostbite knockout goes to whoever inflicted it, hazard poison to nobody',
      DraftKills.of(GARDEVOIR) == 2, DraftKills.of(GARDEVOIR).to_s)

b = PokeBattle_Battle.new
b.pbStartBattle do
  me, foe, foe2 = b.add(0, GARDEVOIR), b.add(1, Mon.new(:PIDGEY)), b.add(3, Mon.new(:RATTATA))
  me.pbUseMove(nil) { foe.pbReduceHP(10) }
  foe.processEffectsEOR { foe.pbReduceHP(90); foe.pbFaint }   # Curse, which plays no animation
  foe2.pbUseMove(nil) do                                       # Rough Skin, then its own Life Orb
    me.pbReduceHP(10)
    foe2.pbEffectsOnMakingHit(nil, foe2, me) { foe2.pbReduceHP(10) }
    foe2.pbReduceHP(90)
    foe2.pbFaint
  end
end
check('a Curse knockout goes to the last hitter, a Life Orb one after Rough Skin to nobody',
      DraftKills.of(GARDEVOIR) == 3, DraftKills.of(GARDEVOIR).to_s)
