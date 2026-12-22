# Draft marks on the Rebornverse engine: what Reborn and Rejuvenation share (the banners, whose Pokemon get a mark).
# Each game's marks.rb draws them on its own screens and says which foes can be caught. Which mark (a gold check or a
# red X) is the player's per-save choice (core/marks.rb).
#
# The PC and summary mark goes on the player's own Pokemon (their party, a lent team excluded: DraftRoster.own, and
# their PC); never on an egg or on someone else's Pokemon shown in a summary. The battle banner goes on a foe the
# player can catch: DRAFTED on one whose family is drafted and, with Red X or Both chosen, UNDRAFTED on one whose
# family isn't (Red X drops DRAFTED).
# Nothing shows while the draft isn't in force (DraftRoster.in_force?: no link, an empty roster, or the player playing
# as someone else).
module DraftMarks
  BANNER = 'Graphics/Pictures/Draft/banner'                # 57x14, the gold check and DRAFTED
  UNDRAFTED_BANNER = 'Graphics/Pictures/Draft/banner_undrafted'   # 67x14, the red X and UNDRAFTED
  BOX_BADGE = [42, 44]       # mark in a box icon's 64x64 frame: bottom right, clear of the next icon
  SUMMARY_BADGE = [4, 158]   # under the shiny star (2, 134), in the strip left of the Pokemon's picture

  class << self
    # The mark on a box icon or summary page (BADGE, CROSS or nil): the player's own Pokemon only.
    def mark_for(pkmn)
      return nil if pkmn.nil? || !DraftRoster.in_force? || pkmn.isEgg?
      pic = mark(DraftRoster.drafted?(pkmn.dexnum, pkmn.form))
      pic && own?(pkmn) ? pic : nil
    end

    # In the player's party (a lent team isn't theirs: DraftRoster.own) or their PC.
    def own?(pkmn)
      return false if $Trainer.nil?
      return true if DraftRoster.own($Trainer.party).any? { |p| p.equal?(pkmn) }
      $PokemonStorage.respond_to?(:contains?) && $PokemonStorage.contains?(pkmn)
    end

    # The banner on a foe the player can catch now (catchable?, the game's own rule), or nil. `shown` is who the
    # databox shows: Illusion's disguise, like the owned ball does.
    def banner_for(battler, shown)
      return nil unless DraftRoster.in_force? && catchable?(battler)
      pkmn = shown.pokemon
      return nil if pkmn.nil?
      case battle_mark(DraftRoster.drafted?(pkmn.dexnum, pkmn.form))
      when BADGE then BANNER
      when CROSS then UNDRAFTED_BANNER
      end
    end
  end
end

# Opening the party or the PC reads the roster at once (DraftRoster.soon), so the marks there follow a pick or trade
# made a moment ago. Scripts/Party.rb and Storage.rb, the same in both games.
DraftHook.around('PokemonScreen', :pbPokemonScreen, :roster) do |game, *args|
  DraftRoster.soon
  game.call(*args)
end

DraftHook.around('PokemonStorageScreen', :pbStartScreen, :roster) do |game, *args|
  DraftRoster.soon
  game.call(*args)
end
