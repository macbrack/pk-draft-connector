# Knockouts: how many of a trainer's Pokemon each of the player's own Pokemon has knocked out, kept on the Pokemon
# itself (`@draft_kills`, saved with it, so a reset undoes the knockouts of a battle that was never saved, as it
# undoes the battle) and sent with each Pokemon of the box sync (`k`, core/tracker.rb; game-sync-spec.md section 3).
#
# Only trainer battles count, and only the player's own Pokemon get credit: never a partner's, never in a battle
# against another player's game or one fought as another character. A foe that reaches 0 HP is credited, as it
# faints for good, to whoever caused the blow:
# - a move: the Pokemon using it, unless the foe is hurt by its own move;
# - its own move: the player's Pokemon whose Destiny Bond took it, or whose ability or item hurt it for the hit (Rough
#   Skin, Iron Barbs, Rocky Helmet: damage while the game runs the target's on-hit effects); recoil, Life Orb or a
#   self-KO credit nobody;
# - damage between moves (the end of the round): a status's damage (poison, burn, frostbite, Tectonic's leech) goes
#   to whoever inflicted the status; a lingering effect's (Leech Seed, Curse, a trapping move) to the player's
#   Pokemon that last hit the foe; anything else (weather, a field, hazards, items) to nobody.
# Each game names its status and lingering animations and hooks where its statuses are inflicted, its on-hit
# effects run and (Tectonic) its lingering effects deal their damage (kills.rb in its folder): the engine plays an
# animation on the foe just before each kind of damage between moves, which is how the cause is told apart. Hazards
# as a foe comes in count for nobody even when a move forced it in. Only the player's own party counts, never a team
# the game lends them (DraftRoster.own).
#
# Never raises into the battle (AGENTS.md rule 1): every reading goes through respond_to? and nil checks.
module DraftKills
  KILLS = :@draft_kills

  class << self
    # Animation name => the status whose damage it comes before; and the animations of lingering effects. Set by
    # the game's kills.rb.
    attr_accessor :statuses, :lingering

    # How many a Pokemon has knocked out.
    def of(pkmn)
      n = pkmn.instance_variable_get(KILLS) if pkmn
      n.is_a?(Integer) && n > 0 ? n : 0
    end

    # The battle's tracker, nil for one that counts nothing.
    def start(battle)
      return nil if !DraftGame.trainer_battle?(battle) || DraftGame.online_battle?(battle) || DraftGame.other_character?
      Fight.new(battle, DraftRoster.own(DraftGame.party))
    end

    def fight_of(battle)
      battle && battle.instance_variable_get(:@draft_fight)
    end
  end

  # One battle's knockouts. Keyed by the objects themselves: a foe's Pokemon stays the same object while it switches.
  class Fight
    def initialize(battle, party)
      @battle = battle
      @party = party.dup
      @users = []                                    # battlers using a move, innermost last; nil while one comes in
      @marks = {}.compare_by_identity                 # foe battler => the kind of damage about to hit it between moves
      @inflicted = {}.compare_by_identity             # foe's Pokemon => { status => the player's Pokemon that gave it }
      @hit = {}.compare_by_identity                   # foe's Pokemon => the player's Pokemon that last hurt it
      @hitback = nil                                  # the battler whose on-hit effects are running
      @recoil = nil                                   # and the move's recoil among them (Reborn), which is no one's
      @effects_of = nil                               # the battler whose own lasting effects are running
      @bonded = []                                    # the player's battlers with Destiny Bond up as a foe's move began
      @due = {}.compare_by_identity                   # foe's Pokemon => whose blow took it to 0 HP (nil: nobody's)
      @counted = {}.compare_by_identity               # foe's Pokemon already credited for its last faint
    end

    # Runs a move used by `battler` (nil: a Pokemon coming in, whose hazards are nobody's).
    def using(battler)
      @users << battler
      @bonded = own_battlers.select { |b| bonded?(b) && hp(b).to_i > 0 } if battler && foe?(battler)
      yield
    ensure
      @users.pop
      @marks.clear if @users.compact.empty?   # an animation played during a move isn't damage between moves
    end

    # A common animation about to play; between moves, it says what the next damage to that foe is.
    def animation(name, user, targets)
      return unless @users.compact.empty?
      kind = (DraftKills.statuses || {})[name] || ((DraftKills.lingering || []).include?(name) ? :lingering : nil)
      return unless kind
      Array(targets || user).each { |b| @marks[b] = kind if foe?(b) }
    end

    # Runs a hit's effects on `target` (its ability and item hitting back: Rough Skin, Rocky Helmet). Reborn takes the
    # move's own recoil there too: `recoil` is its amount, whose loss stays nobody's.
    def hitting_back(target, recoil = nil)
      was = [@hitback, @recoil]
      @hitback, @recoil = target, recoil
      yield
    ensure
      @hitback, @recoil = was
    end

    # Runs a battler's lasting effects at the end of a round (Tectonic's Curse, Nightmare, Evil Roots), which play no
    # animation: a foe's own effects hurt it like a lingering effect (the last of the player's Pokemon to hit it), and
    # the player's Pokemon's effects (Evil Roots) credit that Pokemon.
    def lasting(battler)
      was, @effects_of = @effects_of, battler
      yield
    ensure
      @effects_of = was
    end

    # A status given to a foe by `by` (nil or the foe itself: nobody's, as with Toxic Spikes).
    def inflicted(battler, status, by)
      return unless foe?(battler) && (pk = pokemon(battler))
      (@inflicted[pk] ||= {})[status] = by.equal?(battler) ? nil : own(by)
    end

    # A battler lost HP, from `before` to its HP now (`amount`: what the game was asked to take, when it says).
    def hurt(battler, before, amount = nil)
      hp = hp(battler)
      return if hp.nil? || before.nil? || hp >= before
      return unless foe?(battler)
      user = @users.last
      pk = pokemon(battler)
      mark = @marks.delete(battler) || (:lingering if @effects_of.equal?(battler))
      user ||= @effects_of if @effects_of && !foe?(@effects_of)
      return if pk.nil?
      by = credit(battler, user, mark, @recoil && amount == @recoil)
      if hp > 0
        @hit[pk] = own(user) if own(user) && !user.equal?(battler)
        return
      end
      @due[pk] = by
      @counted.delete(pk)
    end

    # Runs damage an engine deals by setting HP itself (the Rebornverse's moves): each battler that lost HP meanwhile
    # is hurt as if through pbReduceHP.
    def watching
      all = @battle.respond_to?(:battlers) && @battle.battlers.is_a?(Array) ? @battle.battlers.compact : []
      before = all.map { |b| hp(b) }
      out = yield
      all.each_with_index { |b, i| hurt(b, before[i]) }
      out
    end

    # A battler's faint ran: a foe at 0 HP after it has fainted for good (a boss's broken shield heals it instead).
    def fainted(battler)
      return unless foe?(battler) && hp(battler) == 0 && (pk = pokemon(battler)) && !@counted[pk]
      by = @due.key?(pk) ? @due.delete(pk) : credit(battler, @users.last, nil, false)   # 0 HP without losing it (Perish Song)
      @counted[pk] = true
      by.instance_variable_set(KILLS, DraftKills.of(by) + 1) if by
    end

    private

    def credit(battler, user, mark, recoil)
      return nil if user.nil? && mark.nil?
      return (@inflicted[pokemon(battler)] || {})[mark] if user.nil? && mark.is_a?(Symbol) && mark != :lingering
      return @hit[pokemon(battler)] if user.nil?
      return own(user) unless user.equal?(battler)
      return own(@hitback) if own(@hitback) && !recoil
      bond = @bonded.find { |b| hp(b) == 0 }
      own(bond) if bond
    end

    # The player's own Pokemon in a battler, nil for a foe's, a partner's or a lent one.
    def own(battler)
      return nil if battler.nil? || foe?(battler)
      pk = pokemon(battler)
      pk if pk && @party.any? { |p| p.equal?(pk) }
    end

    def own_battlers
      all = @battle.respond_to?(:battlers) ? @battle.battlers : nil
      all.is_a?(Array) ? all.select { |b| own(b) } : []
    end

    def foe?(battler)
      battler.respond_to?(:index) && battler.index.is_a?(Integer) && battler.index.odd?
    end

    def pokemon(battler)
      battler.respond_to?(:pokemon) ? battler.pokemon : nil
    end

    def hp(battler)
      battler.respond_to?(:hp) ? battler.hp : nil
    end

    def bonded?(battler)
      effects = battler.respond_to?(:effects) ? battler.effects : nil
      effects.is_a?(Hash) && effects[:DestinyBond] == true
    end
  end
end

# The hooks, on the engine's names, the same in every game (each game's kills.rb hooks where its statuses come from).
DraftHook.around('PokeBattle_Battle', :pbStartBattle, :kills) do |game, *args|
  begin
    @draft_fight = DraftKills.start(self)
    game.call(*args)
  ensure
    @draft_fight = nil
  end
end

DraftHook.around('PokeBattle_Battler', :pbUseMove, :kills) do |game, *args, **kw, &blk|
  fight = DraftKills.fight_of(@battle)
  return game.call(*args, **kw, &blk) unless fight
  fight.using(self) { game.call(*args, **kw, &blk) }
end

# A Pokemon coming in: its entry hazards are nobody's, even when a move (Dragon Tail, Roar) forced it in.
DraftHook.around('PokeBattle_Battle', :pbOnActiveOne, :kills) do |game, *args|
  fight = @draft_fight
  return game.call(*args) unless fight
  fight.using(nil) { game.call(*args) }
end

DraftHook.around('PokeBattle_Battle', :pbCommonAnimation, :kills) do |game, name, user = nil, targets = nil, *rest|
  @draft_fight.animation(name, user, targets) if @draft_fight
  game.call(name, user, targets, *rest)
end

# Asked every time a battler loses HP, so a battle that counts nothing goes straight to the game's own.
DraftHook.around('PokeBattle_Battler', :pbReduceHP, :kills) do |game, *args, **kw|
  fight = DraftKills.fight_of(@battle)
  return game.call(*args, **kw) unless fight
  before = hp
  out = game.call(*args, **kw)
  fight.hurt(self, before, args[0])
  out
end

DraftHook.around('PokeBattle_Battler', :pbFaint, :kills) do |game, *args|
  out = game.call(*args)
  fight = DraftKills.fight_of(@battle)
  fight.fainted(self) if fight
  out
end
