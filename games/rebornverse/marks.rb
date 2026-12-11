# Draft marks on the Rebornverse engine: what Reborn and Rejuvenation share (the pictures, whose Pokemon get a check,
# the per-save switch). Each game's marks.rb draws them on its own screens and says which foes can be caught.
#
# The check badge goes on the player's own drafted Pokemon (their party, a lent team excluded: DraftRoster.own, and
# their PC) unless they hid the checks for that save; never on an egg or on someone else's Pokemon shown in a
# summary. The DRAFTED banner goes on a foe the player can catch whose family is drafted. Nothing shows while the
# draft isn't in force (DraftRoster.in_force?: no link, an empty roster, or the player playing as someone else).
module DraftMarks
  BADGE = 'Graphics/Pictures/Draft/badge'     # 14x14
  BANNER = 'Graphics/Pictures/Draft/banner'   # 57x14
  BOX_BADGE = [42, 44]       # badge in a box icon's 64x64 frame: bottom right, clear of the next icon
  SUMMARY_BADGE = [4, 158]   # under the shiny star (2, 134), in the strip left of the Pokemon's picture

  class << self
    # The check badge on a box icon or summary page: the player's own drafted Pokemon, unless they hid the checks.
    def badge?(pkmn)
      badges_shown? && own_drafted?(pkmn)
    end

    # Saved with the game in $PokemonGlobal. A save from before this option has nil there: shown.
    def badges_shown?
      !($PokemonGlobal && $PokemonGlobal.draft_checks_hidden)
    end

    # The player's own Pokemon whose family the draft includes.
    def own_drafted?(pkmn)
      return false if pkmn.nil? || !DraftRoster.in_force? || pkmn.isEgg? || !DraftRoster.drafted?(pkmn.dexnum)
      own?(pkmn)
    end

    # In the player's party (a lent team isn't theirs: DraftRoster.own) or their PC.
    def own?(pkmn)
      return false if $Trainer.nil?
      return true if DraftRoster.own($Trainer.party).any? { |p| p.equal?(pkmn) }
      $PokemonStorage.respond_to?(:contains?) && $PokemonStorage.contains?(pkmn)
    end

    # A foe the player can catch now (catchable?, the game's own rule) whose family is drafted. `shown` is who the
    # databox shows: Illusion's disguise, like the owned ball does.
    def catchable_drafted?(battler, shown)
      return false unless DraftRoster.in_force? && catchable?(battler)
      pkmn = shown.pokemon
      !pkmn.nil? && DraftRoster.drafted?(pkmn.dexnum)
    end
  end
end

class PokemonGlobalMetadata
  attr_accessor :draft_checks_hidden
end
