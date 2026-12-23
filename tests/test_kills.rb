# Knockouts (core/kills.rb, games/rebornverse/kills.rb): which of the player's Pokemon gets each trainer Pokemon it
# knocks out, kept on the Pokemon and sent with the box sync. The stand-ins below play a battle the way the
# Rebornverse engine calls these methods (Battler.rb, Battle.rb, Battle_Effects.rb).
require_relative 'support/rejuvenation'
require 'json'

Mon = Struct.new(:dexnum, :species, :form, :level, :egg) { def isEgg?; egg; end }
CHARIZARD, VENUSAUR, PARTNER = Mon.new(6, :CHARIZARD, 0, 40), Mon.new(3, :VENUSAUR, 0, 40), Mon.new(9, :BLASTOISE, 0, 40)
$Trainer = Struct.new(:name, :numbadges, :party, :id, :badges).new('Aby', 3, [CHARIZARD, VENUSAUR], 111)
$PokemonStorage = Struct.new(:boxes).new([])
$game_switches = {}

Foe = Struct.new(:name) { def fullname; "Gym Leader #{name}"; end }

class PokeBattle_Battler
  attr_accessor :index, :pokemon, :hp, :effects, :ability, :item, :status
  def initialize(battle, index, pokemon, hp = 100)
    @battle, @index, @pokemon, @hp, @effects = battle, index, pokemon, hp, { DestinyBond: false }
  end
  def pbReduceHP(amt, anim = false, emercheck = true, message: nil)
    amt = [amt, @hp].min
    @hp -= amt
    amt
  end
  def pbFaint(showMessage = true)
    return true if @hp > 0 || @fainted
    if @shield   # a boss's shield: back to full instead of fainting
      @shield = false
      @hp = 100
      return false
    end
    @fainted = true
  end
  def shield!; @shield = true; self; end
  def pbEffectsOnDealingDamage(move, user, target, damage, innards = 0)
    yield
  end
  def pbUseMove(choice, flags = {})
    yield
  end
  def pbPoison(attacker, toxic = false, message: nil)
    @status = :POISON
    @battle.pbCommonAnimation('Poison', self, nil)
  end
  def pbBurn(attacker, message: nil)
    @status = :BURN
    @battle.pbCommonAnimation('Burn', self, nil)
  end
end

# Battle_Move.rb: a move's damage comes off the target's HP directly, not through pbReduceHP.
class PokeBattle_Move
  attr_reader :recoil
  def initialize(battle, recoil: 0) @battle, @recoil = battle, recoil end
  def pbReduceHPDamage(damage, attacker, opponent, hitnum = 0)
    opponent.hp -= [damage, opponent.hp].min
  end
end

class PokeBattle_Battle
  attr_reader :battlers
  def initialize(trainer: true, online: false)
    @opponent, @online, @battlers = (trainer ? Foe.new('Julia') : nil), online, []
  end
  def isOnline?; @online; end
  def add(index, pokemon, hp = 100)
    (@battlers[index] = PokeBattle_Battler.new(self, index, pokemon, hp))
  end
  def pbStartBattle(canlose = false)
    yield self
    @decision = 1
  end
  def pbCommonAnimation(name, attacker = nil, opponent = nil, hitnum = 0); end
  def pbOnActiveOne(pkmn)
    yield
  end
  # The end of the round: an animation on the battler, then its damage, then its faint (pbEndOfRoundPhase).
  def residual(battler, anim, amt)
    pbCommonAnimation(anim, battler, nil) if anim
    battler.pbReduceHP(amt)
    battler.pbFaint if battler.hp <= 0
  end
end
DraftHook.install

kills = -> { [DraftKills.of(CHARIZARD), DraftKills.of(VENUSAUR)] }
reset = -> { [CHARIZARD, VENUSAUR, PARTNER].each { |m| m.remove_instance_variable(:@draft_kills) if m.instance_variable_defined?(:@draft_kills) } }
# One battle: Charizard (0) and Venusaur (2) on the player's side, `foes` (1, 3) on the other.
battle = lambda do |trainer: true, online: false, &blk|
  b = PokeBattle_Battle.new(trainer: trainer, online: online)
  b.pbStartBattle do
    me, ally = b.add(0, CHARIZARD), b.add(2, VENUSAUR)
    blk.(b, me, ally, b.add(1, Mon.new(16, :PIDGEY, 0, 30)), b.add(3, Mon.new(19, :RATTATA, 0, 30)))
  end
  b
end
hit = ->(user, target, amt) { user.pbUseMove(nil) { target.pbReduceHP(amt); target.pbFaint if target.hp <= 0 } }

battle.() { |_, me, _, foe, _| hit.(me, foe, 100) }
check('a move that knocks a trainer Pokemon out is the user\'s knockout', kills.() == [1, 0], kills.().inspect)

battle.() { |_, me, ally, foe, foe2| hit.(me, foe, 60); hit.(ally, foe, 40); hit.(ally, foe2, 30) }
check('the blow that knocks it out counts, not earlier damage', kills.() == [1, 1], kills.().inspect)

battle.() { |_, me, _, foe, _| hit.(me, foe, 100); foe.pbFaint }
check('a faint asked about twice counts once', kills.() == [2, 1], kills.().inspect)

reset.()
battle.(trainer: false) { |_, me, _, foe, _| hit.(me, foe, 100) }
check('a wild battle counts nothing', kills.() == [0, 0])
battle.(online: true) { |_, me, _, foe, _| hit.(me, foe, 100) }
check('nor one against another player\'s game', kills.() == [0, 0])
$game_switches[:NotPlayerCharacter] = true
battle.() { |_, me, _, foe, _| hit.(me, foe, 100) }
$game_switches[:NotPlayerCharacter] = false
check('nor one fought as another character', kills.() == [0, 0])

battle.() do |b, me, _, foe, _|
  partner = b.add(2, PARTNER)
  hit.(partner, foe, 100)
  hit.(foe, me, 100)
end
check('a partner\'s knockout is nobody\'s, and the foe\'s own are never counted', kills.() == [0, 0] && DraftKills.of(PARTNER) == 0)

battle.() do |b, me, ally, foe, foe2|
  me.pbUseMove(nil) { foe.pbPoison(me, true) }
  b.residual(foe, 'Poison', 100)
  ally.pbUseMove(nil) { foe2.pbBurn(ally) }
  hit.(me, foe2, 50)
  b.residual(foe2, 'Burn', 50)
end
check('poison and burn knockouts go to whoever inflicted them', kills.() == [1, 1], kills.().inspect)

reset.()
battle.() do |b, me, _, foe, foe2|
  me.pbUseMove(nil) { foe.pbPoison(me) }
  b.residual(foe, nil, 100)   # sandstorm first: no animation on the battler
  foe2.pbPoison(foe2)          # Toxic Spikes, or a Toxic Orb of its own
  b.residual(foe2, 'Poison', 100)
end
check('weather knocking out a poisoned foe, or poison nobody of theirs gave, counts nothing', kills.() == [0, 0], kills.().inspect)

battle.() do |b, me, ally, foe, foe2|
  hit.(ally, foe, 10)
  b.residual(foe, 'LeechSeed', 90)
  hit.(me, foe2, 10)
  b.residual(foe2, 'Wrap', 90)
end
check('Leech Seed and a trapping move go to the Pokemon that last hit it', kills.() == [1, 1], kills.().inspect)

reset.()
battle.() do |b, me, _, foe, foe2|
  me.pbUseMove(nil) { b.pbOnActiveOne(foe) { foe.pbReduceHP(100); foe.pbFaint } }   # Dragon Tail into Stealth Rock
  hit.(me, foe2, 10)
  b.residual(foe2, nil, 90)   # a field's damage
end
check('hazards and a field\'s damage are nobody\'s, even when a move forced the foe in', kills.() == [0, 0], kills.().inspect)

battle.() do |_, me, _, foe, foe2|
  foe.pbUseMove(nil) { foe.pbReduceHP(100); foe.pbFaint }   # Explosion
  foe2.pbUseMove(nil) { me.pbReduceHP(10); foe2.pbReduceHP(100); foe2.pbFaint }   # Life Orb, recoil
end
check('a foe knocked out by its own move counts for nobody', kills.() == [0, 0], kills.().inspect)

battle.() do |_, me, ally, foe, foe2|
  me.effects[:DestinyBond] = true
  foe.pbUseMove(nil) { me.pbReduceHP(100); me.pbFaint; foe.pbReduceHP(100); foe.pbFaint }
  # Rocky Helmet: the game runs the hit's effects on the move's user, with its target (Battler.rb).
  foe2.pbUseMove(nil) do
    ally.pbReduceHP(10)
    foe2.pbEffectsOnDealingDamage(PokeBattle_Move.new(nil), foe2, ally, 10) { foe2.pbReduceHP(100) }
    foe2.pbFaint
  end
end
check('Destiny Bond and Rocky Helmet go to the Pokemon carrying them', kills.() == [1, 1], kills.().inspect)

reset.()
battle.() do |b, me, ally, foe, foe2|
  # Rough Skin on Charizard, then the foe's Life Orb after the hit's effects: the Life Orb is nobody's.
  foe.pbUseMove(nil) do
    me.pbReduceHP(10)
    foe.pbEffectsOnDealingDamage(PokeBattle_Move.new(nil), foe, me, 10) { foe.pbReduceHP(10) }
    foe.pbReduceHP(90)
    foe.pbFaint
  end
  # Reborn takes a move's recoil among the hit's effects: 40 damage at a third is 13.
  recoil = PokeBattle_Move.new(nil, recoil: 1.0 / 3)
  foe2.hp = 13
  foe2.pbUseMove(nil) do
    ally.pbReduceHP(40)
    foe2.pbEffectsOnDealingDamage(recoil, foe2, ally, 40) { foe2.pbReduceHP(13) }
    foe2.pbFaint
  end
end
check('a foe knocked out by its own Life Orb or recoil after being hurt back counts for nobody', kills.() == [0, 0],
      kills.().inspect)

# A team the game lends: the player's own party set aside while a rental is out (parked_parties).
lent = Mon.new(25, :PIKACHU, 0, 50)
$Trainer.party = [lent]
$game_variables = { 543 => [lent] }
b = PokeBattle_Battle.new
b.pbStartBattle { hit.(b.add(0, lent), b.add(1, Mon.new(16, :PIDGEY, 0, 30)), 100) }
$Trainer.party = [CHARIZARD, VENUSAUR]
$game_variables = nil
check('a lent Pokemon\'s knockout is nobody\'s', DraftKills.of(lent) == 0)

reset.()
battle.() do |_, me, _, foe, _|
  foe.shield!
  hit.(me, foe, 100)
  check('a boss\'s broken shield isn\'t a knockout', kills.() == [0, 0], kills.().inspect)
  hit.(me, foe, 100)
end
check('its last one is', kills.() == [1, 0], kills.().inspect)

hit.(PokeBattle_Battle.new.add(0, CHARIZARD), PokeBattle_Battle.new.add(1, Mon.new(16, :PIDGEY, 0, 30)), 100)
check('outside a battle the hooks count nothing', kills.() == [1, 0])

reset.()
battle.() do |b, me, ally, foe, foe2|
  move = PokeBattle_Move.new(b)
  me.pbUseMove(nil) { move.pbReduceHPDamage(100, me, foe) }
  foe.pbFaint   # fainted later, out of the move
  ally.pbUseMove(nil) { move.pbReduceHPDamage(10, ally, foe2) }
  b.residual(foe2, 'Curse', 90)
end
check('a move\'s damage taken off HP directly counts too, for the knockout and as the last hit', kills.() == [1, 1], kills.().inspect)

# Sent with each Pokemon: `k` only once it has one, so a post stays as before for the rest.
VENUSAUR.instance_variable_set(:@draft_kills, nil)   # none, or never set: no `k`
body = JSON.parse(DraftTracker.payload({ 'code' => 'c' }, DraftTracker.collect, {}))
check('the box sync sends each Pokemon\'s knockouts', body['party'].map { |m| m['k'] } == [1, nil], body['party'].inspect)

# And whether it's shiny (Scripts/Pokemon.rb's isShiny?), only when it is.
def CHARIZARD.isShiny?; true; end
def VENUSAUR.isShiny?; false; end
body = JSON.parse(DraftTracker.payload({ 'code' => 'c' }, DraftTracker.collect, {}))
check('the box sync says which Pokemon are shiny', body['party'].map { |m| m['shiny'] } == [true, nil], body['party'].inspect)
