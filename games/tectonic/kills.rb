# Knockouts in Tectonic (core/kills.rb): the animations its statuses (GameData::Status) and trapping moves
# (BattlerEffects.rb's :Trapping) play on a battler just before their damage between moves, and the one method every
# status is inflicted through (Battler_Statuses.rb), given the battler that inflicted it.
DraftKills.statuses = { 'Poison' => :POISON, 'Burn' => :BURN, 'Frozen' => :FROSTBITE, 'LeechSeed' => :LEECHED }
DraftKills.lingering = ['Wrap', 'Clamp', 'FireSpin', 'MagmaStorm', 'SandTomb', 'Infestation', 'ThunderCage', 'BearHug',
                        'KineticGrip', 'MagnetBomb']

DraftHook.around('PokeBattle_Battler', :pbInflictStatus, :kills) do |game, status, count = 0, msg = nil, user = nil|
  out = game.call(status, count, msg, user)
  fight = DraftKills.fight_of(@battle)
  fight.inflicted(self, status, user) if fight
  out
end

# A hit's effects (Battler_UseMove_TriggerEffects.rb): the target's ability and item hitting back (Rough Skin, Rocky
# Helmet) credit the target.
DraftHook.around('PokeBattle_Battler', :pbEffectsOnMakingHit, :kills) do |game, move, user, target|
  fight = DraftKills.fight_of(@battle)
  return game.call(move, user, target) unless fight
  fight.hitting_back(target) { game.call(move, user, target) }
end

# A battler's lasting effects at the end of the round (Battler_EffectHandling.rb): Curse, Nightmare and the rest play no
# animation before their damage.
DraftHook.around('PokeBattle_Battler', :processEffectsEOR, :kills) do |game|
  fight = DraftKills.fight_of(@battle)
  return game.call unless fight
  fight.lasting(self) { game.call }
end
