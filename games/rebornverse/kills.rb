# Knockouts in the Rebornverse engine (Reborn and Rejuvenation; core/kills.rb): the animations pbEndOfRoundPhase
# (Battle.rb) plays on a battler just before each kind of damage between moves, the methods that inflict a damaging
# status (Battle_Effects.rb), each given the battler that inflicted it, and a move's damage, which
# PokeBattle_Move#pbReduceHPDamage (Battle_Move.rb) takes off the target's HP itself, not through pbReduceHP (its
# arguments differ between the two games, so it's watched whole).
DraftKills.statuses = { 'Poison' => :POISON, 'Burn' => :BURN, 'Frostbite' => :FROSTBITE }
DraftKills.lingering = ['LeechSeed', 'Curse', 'Nightmare', 'SaltCure', 'Bind', 'Clamp', 'FireSpin', 'Magma Storm',
                        'SandTomb', 'Wrap', 'Infestation', 'Whirlpool']

{ pbPoison: :POISON, pbBurn: :BURN, pbFrostbite: :FROSTBITE }.each do |name, status|
  DraftHook.around('PokeBattle_Battler', name, :kills) do |game, attacker = nil, *rest, **kw|
    out = game.call(attacker, *rest, **kw)
    fight = DraftKills.fight_of(@battle)
    fight.inflicted(self, status, attacker) if fight
    out
  end
end

DraftHook.around('PokeBattle_Move', :pbReduceHPDamage, :kills) do |game, *args, **kw|
  fight = DraftKills.fight_of(@battle)
  return game.call(*args, **kw) unless fight
  fight.watching { game.call(*args, **kw) }
end

# A hit's effects (Battler.rb, called on the move's user with its target): the target's ability and item hitting back
# (Rough Skin, Iron Barbs, Rocky Helmet, Aftermath) credit the target; Reborn takes the move's recoil there too.
DraftHook.around('PokeBattle_Battler', :pbEffectsOnDealingDamage, :kills) do |game, move, user, target, damage, *rest, **kw|
  fight = DraftKills.fight_of(@battle)
  return game.call(move, user, target, damage, *rest, **kw) unless fight
  share = move.respond_to?(:recoil) ? move.recoil : nil
  recoil = [1, (damage * share).floor].max if share.is_a?(Numeric) && share > 0 && damage.is_a?(Numeric)
  fight.hitting_back(target, recoil) { game.call(move, user, target, damage, *rest, **kw) }
end
