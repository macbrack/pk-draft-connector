# Rejuvenation: keeps the Pokemon the player didn't draft out of their battles (the roster: DraftRoster).
#
# Blocking uses the engine's own battle-only flag, PokemonBattle_Pokemon#unusable (Malicious Moths sets it): such a
# Pokemon can't be switched in ("...isn't responding!"), is greyed out in the battle party screen and doesn't count
# as able to fight. It's set on the undrafted members of the player's own party as a battle starts and taken off
# when it ends, so the save never keeps it. Undrafted Pokemon stay in the party and boxes (trades, gifts, events).
# Only the player's own Pokemon are touched: never a partner's, nothing while the player is another character, and
# never a team the game lends them (a cutscene's team swap, a rental, Xen Tower, a Battle Factory run, Chapter 15's
# training rentals). If no drafted party member can fight, the battle is lost at once, as with a fainted party: the
# engine can't start a battle with nobody to send out.
module DraftRoster
  class << self
    # Flags the player's own undrafted Pokemon in the battle's party unusable for this battle; returns the ones it
    # flagged. The party is @party1[0], the player's side (a partner's is @party1[1] and never looked at).
    def block(party)
      return [] if !keeping? || $Trainer.nil? || !party.equal?($Trainer.party)
      own(party).select do |p|
        next false if p.isEgg? || p.unusable || battles?(p.dexnum, p.form)
        p.unusable = true
      end
    end

    # The party's Pokemon that are the player's own. To lend the player a team the game parks their real party
    # (parked_parties) and puts the lent one in $Trainer.party; while one is parked only Pokemon from it are the
    # player's, so a lent team is left alone and the Battle Tower or a Pokemon selection, which pick from the
    # player's party, still are. Chapter 15's training rentals (variable 543) are lent wherever they are.
    def own(party)
      parked = parked_parties
      lent = $game_variables && $game_variables[543].is_a?(Array) ? $game_variables[543] : []
      party.compact.select do |p|
        next false if lent.any? { |q| q.equal?(p) }
        parked.empty? || parked.any? { |q| q.any? { |r| r.equal?(p) } }
      end
    end

    # The player's real party wherever the game has set it aside while lending a team, the places the game's own
    # findAllPokemon (Utilities.rb) looks: a rental (TempPartyStorage, emptied when it's returned), a Pokemon
    # selection and a battle challenge (Battle Tower, Battle Factory), each cleared or flagged off when it ends, and
    # PlayerDataBackup (lent_backup).
    def parked_parties
      vars = $game_variables
      global = $PokemonGlobal
      selection = global.respond_to?(:pokemonSelectionOriginalParty) ? global.pokemonSelectionOriginalParty : nil
      challenge = global.respond_to?(:challenge) ? global.challenge : nil
      bc = challenge.respond_to?(:bc) ? challenge.bc : nil
      [vars ? vars[:TempPartyStorage] : nil, lent_backup, selection,
       bc.respond_to?(:inProgress) && bc.inProgress ? bc.oldParty : nil]
        .select { |q| q.is_a?(Array) && !q.empty? && !q.equal?($Trainer.party) }
    end

    # PlayerDataBackup's party while a team is lent over it: Xen Tower (which clears it at the end) or a cutscene's
    # team swap. The game never clears it after a swap or character switch, so it stays behind once the player's
    # party is back and may later be replaced by another array (a same-size Pokemon selection). A swap is live only
    # while the party shares no Pokemon with the backup and none is the player's own catch (a lent team is built
    # under its trainer's ID), so a stale backup never stops the player's later Pokemon being blocked.
    def lent_backup
      backup = $game_variables ? $game_variables[:PlayerDataBackup] : nil
      parked = backup.is_a?(Array) ? backup[0] : nil
      return nil unless parked.is_a?(Array)
      return parked if respond_to?(:xenTowerInProgress, true) && xenTowerInProgress
      party = $Trainer.party.compact
      id = $Trainer.respond_to?(:id) ? $Trainer.id : nil
      return nil if party.any? { |p| parked.any? { |q| q.equal?(p) } }
      return nil if party.any? { |p| p.respond_to?(:trainerID) && p.trainerID == id }
      parked
    end

    def unblock(marked)
      marked.each { |p| p.remove_instance_variable(:@unusable) if p.instance_variable_defined?(:@unusable) }
    end

    # Whether flagging left the player's party with nobody to send out (and it had someone before).
    def nobody_left?(party, marked)
      return false if marked.empty?
      party.compact.none? { |p| p.hp > 0 && !p.isEgg? && !p.unusable }
    end
  end
end

DraftHook.around('PokeBattle_Battle', :pbStartBattle, :roster) do |game, canlose = false|
  begin
    party = @party1.is_a?(Array) ? @party1[0] : nil   # [the player's party, a partner's]
    marked = DraftRoster.block(party)
    if DraftRoster.nobody_left?(party, marked)
      Kernel.pbMessage(DraftRoster.nobody_message)
      return @decision = 2   # a loss: the caller blacks the player out unless the battle can be lost
    end
    game.call(canlose)
  ensure
    DraftRoster.unblock(marked) if marked
    DraftUpdate.battled
  end
end

# The engine picks who to send out first by this, which (unlike switching) doesn't look at the flag.
DraftHook.around('PokeBattle_Battle', :pbFindNextUnfainted, :roster) do |game, party, start = 0, *rest|
  i = game.call(party, start, *rest)
  i = game.call(party, i + 1, *rest) while i >= 0 && party[i].unusable
  i
end
