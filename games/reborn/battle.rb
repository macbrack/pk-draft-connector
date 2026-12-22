# Reborn: keeps the Pokemon the player didn't draft out of their battles (the roster: DraftRoster).
#
# Reborn's battles have no battle-only "unusable" flag (Rejuvenation's), so the connector keeps its own: as a battle
# starts, the undrafted members of the player's own party are marked, and the battle treats them as unable to
# fight while the mark lasts: never sent out first (pbFindNextUnfainted), not counted as able, so a battle where only
# they are left is lost (pbPokemonCount, which "all fainted" asks), and switching to one says "...isn't
# responding!" (pbCanSwitchLax?, which the party screen, forced switches and pbCanChooseNonActive? all ask). The mark
# comes off as the battle ends, whatever happens, so it's never saved and nothing outside battle changes. Undrafted
# Pokemon stay in the party and boxes (trades, gifts, events).
#
# Only the player's own Pokemon are marked. A partner's share the battle's party (@party1 holds the player's, then
# the partner's) but are never in $Trainer.party. Nothing is marked while the player plays as someone else
# (DraftRoster.keeping?, which also keeps every Pokemon of theirs out once an out-of-date connector's hour is up:
# core/update.rb), and a team the game lends them is left alone: a Battle Factory run's rentals, while their
# real party is set aside. The Battle Tower and a Pokemon selection pick from the player's own party, so those are
# still blocked. If no drafted party member can fight, the battle is lost at once, as with a fainted party: the engine
# can't start a battle with nobody to send out.
#
# An online battle against another player's game is left alone: both games play it out move by move, so a Pokemon
# only one of them won't send out would split the two battles apart.
module DraftRoster
  class << self
    # Marks the player's own undrafted Pokemon in this battle's party; returns the ones it marked.
    def block(party)
      return [] if !keeping? || $Trainer.nil? || !party.is_a?(Array)
      own($Trainer.party).select do |p|
        next false if p.isEgg? || p.draft_blocked || !party.any? { |q| q.equal?(p) } || battles?(p.dexnum, p.form)
        p.draft_blocked = true
      end
    end

    # The party's Pokemon that are the player's own: while the game has set their real party aside to lend them
    # another, only Pokemon from it.
    def own(party)
      parked = parked_parties
      party.compact.select { |p| parked.empty? || parked.any? { |q| q.any? { |r| r.equal?(p) } } }
    end

    # The player's real party wherever the game sets it aside while another is in $Trainer.party: a Pokemon
    # selection (Selection.rb, cleared when it ends) and a battle challenge (OrgBattle.rb's BattleChallengeData
    # keeps it as @oldParty, with no reader, while the challenge is in progress).
    def parked_parties
      global = $PokemonGlobal
      selection = global.respond_to?(:pokemonSelectionOriginalParty) ? global.pokemonSelectionOriginalParty : nil
      challenge = global.respond_to?(:challenge) ? global.challenge : nil
      data = challenge && challenge.instance_variable_get(:@bc)
      old = data.respond_to?(:inProgress) && data.inProgress ? data.instance_variable_get(:@oldParty) : nil
      [selection, old].select { |q| q.is_a?(Array) && !q.empty? && !q.equal?($Trainer.party) }
    end

    # An online battle against another player's game (Online/Battle_Online.rb).
    def online?(battle)
      battle.respond_to?(:isOnline?) && battle.isOnline?
    end

    # Takes the mark off, leaving nothing behind in the save.
    def unblock(marked)
      marked.each { |p| p.remove_instance_variable(:@draft_blocked) if p.instance_variable_defined?(:@draft_blocked) }
    end

    # Whether marking left the player's party with nobody to send out (and it had someone before).
    def nobody_left?(marked)
      !marked.empty? && $Trainer.party.compact.none? { |p| p.hp > 0 && !p.isEgg? && !p.draft_blocked }
    end
  end
end

DraftHook.around('PokeBattle_Battle', :pbStartBattle, :roster) do |game, canlose = false|
  begin
    @draft_marked = DraftRoster.online?(self) ? [] : DraftRoster.block(@party1)
    if DraftRoster.nobody_left?(@draft_marked)
      Kernel.pbMessage(DraftRoster.nobody_message)
      return @decision = 2   # a loss: the caller blacks the player out unless the battle can be lost
    end
    game.call(canlose)
  ensure
    DraftRoster.unblock(@draft_marked) if @draft_marked
    DraftUpdate.battled
    @draft_marked = nil
  end
end

# How many in a party can fight, which "all fainted" (pbAllFainted?, pbJudge) asks: marked ones can't. Asked every
# turn, so a battle with nothing marked goes straight to the game's own count.
DraftHook.around('PokeBattle_Battle', :pbPokemonCount, :roster) do |game, party|
  return game.call(party) if @draft_marked.nil? || @draft_marked.empty?
  game.call(party.reject { |p| p && p.draft_blocked })
end

# Who to send out first. The engine picks by this, which doesn't ask pbCanSwitchLax?.
DraftHook.around('PokeBattle_Battle', :pbFindNextUnfainted, :roster) do |game, party, start, finish = -1|
  i = game.call(party, start, finish)
  i = game.call(party, i + 1, finish) while i >= 0 && party[i].draft_blocked
  i
end

# Says why, where the game would otherwise switch in a Pokemon the draft keeps out.
DraftHook.around('PokeBattle_Battle', :pbCanSwitchLax?, :roster) do |game, idxPokemon, pkmnidxTo, showMessages|
  party = pkmnidxTo >= 0 ? pbParty(idxPokemon) : nil
  pkmn = party && party[pkmnidxTo]
  if pkmn && pkmn.draft_blocked
    pbDisplayPaused(_INTL("{1} isn't responding!", pkmn.name)) if showMessages
    return false
  end
  game.call(idxPokemon, pkmnidxTo, showMessages)
end

class PokeBattle_Pokemon
  attr_accessor :draft_blocked   # set only during a battle (DraftRoster.block)
end
