# Tectonic: keeps the Pokemon the player didn't draft out of their battles (the roster: DraftRoster).
#
# Tectonic has no battle-only "unusable" flag, so the connector keeps its own: as a battle starts, the undrafted
# members of the player's own party are marked, and Pokemon#able? is false for them while the mark lasts. Everything
# in battle that asks whether a Pokemon can fight goes through able? (the first send-out, switching, the party
# screen, "all fainted", the perfect-battle count), so they're never sent out and a battle where only they are left
# is lost. Switching to one says "...isn't responding!". The mark comes off as the battle ends, whatever happens, so
# it's never saved and nothing outside battle changes. Undrafted Pokemon stay in the party and boxes.
#
# Only the player's own Pokemon are marked: a partner's are never in $Trainer.party, and a team the game lends them
# (a Battle Frontier challenge's rentals, while their real party is set aside) is left alone; a challenge fought
# with their own Pokemon (the Battle Monument) is still blocked. If no drafted party member can fight, the battle is
# lost at once, as with a fainted party.
#
# A Cable Club link battle is left alone: both games play it out move by move, so a Pokemon only one of them won't
# send out would split the two battles apart.
module DraftRoster
  class << self
    # Marks the player's own undrafted Pokemon in this battle's party; returns the ones it marked.
    def block(party)
      return [] if !in_force? || $Trainer.nil? || !party.is_a?(Array)
      own($Trainer.party).select do |p|
        next false if p.egg? || !party.any? { |q| q.equal?(p) } || drafted?(DraftGame.species_number(p.species))
        p.draft_blocked = true
      end
    end

    # The party's Pokemon that are the player's own: while a Battle Frontier challenge has set their real party
    # aside to lend them rentals, only Pokemon from that party.
    def own(party)
      parked = parked_party
      party.compact.select { |p| parked.nil? || parked.any? { |q| q.equal?(p) } }
    end

    # The player's real party while a challenge lends them another (BattleChallengeData keeps it as @oldParty, with
    # no reader), nil otherwise.
    def parked_party
      challenge = $PokemonGlobal.respond_to?(:challenge) ? $PokemonGlobal.challenge : nil
      data = challenge && challenge.instance_variable_get(:@bc)
      return nil unless data.respond_to?(:inProgress) && data.inProgress
      old = data.instance_variable_get(:@oldParty)
      old.is_a?(Array) && !old.equal?($Trainer.party) ? old : nil
    end

    # A Cable Club battle against another player's game (the Chasm Cable Club plugin's battle class).
    def linked?(battle)
      defined?(PokeBattle_CableClub) && battle.is_a?(PokeBattle_CableClub)
    end

    # Takes the mark off, leaving nothing behind in the save.
    def unblock(marked)
      marked.each { |p| p.remove_instance_variable(:@draft_blocked) if p.instance_variable_defined?(:@draft_blocked) }
    end

    # Whether marking left the player's party with nobody to send out (and it had someone before).
    def nobody_left?(marked)
      !marked.empty? && $Trainer.party.compact.none? { |p| p.able? }
    end
  end

  # Pokemon: able? is false while the battle has it marked.
  module PokemonHook
    attr_accessor :draft_blocked

    def able?(*args)
      return false if @draft_blocked
      super
    end
  end

  module BattleHook
    def pbStartBattle
      marked = DraftRoster.linked?(self) ? [] : DraftRoster.block(@party1)
      if DraftRoster.nobody_left?(marked)
        pbMessage(_INTL("{1} has no drafted Pokémon that can battle!", $Trainer.name))
        return @decision = 2   # a loss: the caller blacks the player out unless the battle can be lost
      end
      super
    ensure
      DraftRoster.unblock(marked) if marked
    end

    # Says why, where the game would otherwise say "...has no energy left to battle!".
    def pbCanSwitchLax?(idxBattler, idxParty, partyScene = nil)
      party = idxParty >= 0 ? pbParty(idxBattler) : nil
      pkmn = party && party[idxParty]
      if pkmn && pkmn.draft_blocked
        partyScene.pbDisplay(_INTL("{1} isn't responding!", pkmn.name)) if partyScene
        return false
      end
      super
    end
  end
end

class Pokemon
  prepend DraftRoster::PokemonHook
end

class PokeBattle_Battle
  prepend DraftRoster::BattleHook
end
