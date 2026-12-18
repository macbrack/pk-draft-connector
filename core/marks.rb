# Draft marks, what every game shares: the player's per-save choice of marks and which picture a Pokemon gets by
# it. Each game's marks.rb decides whose Pokemon are marked and draws the pictures on its own screens.
#
# The choices (Draft Checks in the game's options, or Rejuvenation's PC box menu):
# - Checks (the default): a gold check on the player's own drafted Pokemon in the PC and summary, and the DRAFTED
#   mark on a catchable foe whose family is drafted.
# - Red X: a red X on the player's own Pokemon they can't use (undrafted), and the UNDRAFTED mark on a catchable foe
#   whose family isn't drafted. Drafted ones get nothing.
# - Both: the gold check on drafted ones and the red X on undrafted ones, in the PC, summary and battle.
# - Hide: no marks in the PC or summary. Battles keep the DRAFTED mark, as they always have.
module DraftMarks
  BADGE = 'Graphics/Pictures/Draft/badge'   # 14x14 gold check: drafted
  CROSS = 'Graphics/Pictures/Draft/cross'   # 14x14 red X: not drafted, so not usable in battle
  STYLES = %i[checks crosses both hidden].freeze  # in the order the choice lists them: Checks, Red X, Both, Hide
  OPTION_HELP = "Gold checks on drafted Pokémon, red X's on the ones you can't use, or both."

  class << self
    # Saved with the game in $PokemonGlobal. draft_checks_hidden is the older Show / Hide switch (a save from before
    # this choice, or one an older connector wrote, keeps meaning what it did); draft_marks_style holds Red X or Both.
    # Both nil, or no game loaded: checks.
    def style
      global = $PokemonGlobal
      return :checks if global.nil?
      return :hidden if global.draft_checks_hidden
      saved = global.draft_marks_style
      saved == :crosses || saved == :both ? saved : :checks
    end

    def style=(style)
      $PokemonGlobal.draft_checks_hidden = (style == :hidden)
      $PokemonGlobal.draft_marks_style = (style == :crosses || style == :both ? style : nil)
    end

    # The picture a Pokemon of the player's gets in the PC and summary, by whether its family is drafted: BADGE,
    # CROSS or nil.
    def mark(drafted)
      pick(style, drafted)
    end

    # The same for a catchable foe in battle, which Hide leaves as it was: checks.
    def battle_mark(drafted)
      current = style
      pick(current == :hidden ? :checks : current, drafted)
    end

    def pick(style, drafted)
      case style
      when :checks then drafted ? BADGE : nil
      when :crosses then drafted ? nil : CROSS
      when :both then drafted ? BADGE : CROSS
      end
    end
  end
end

class PokemonGlobalMetadata
  attr_accessor :draft_checks_hidden, :draft_marks_style
end
