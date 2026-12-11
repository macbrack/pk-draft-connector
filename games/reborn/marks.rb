# Reborn's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster). Who gets a
# mark, and the pictures, are shared with Rejuvenation (games/rebornverse/marks.rb).
#
# - PC boxes (and the box screen's party tab): a gold check badge in the bottom right of each of the player's own
#   drafted Pokemon. Drawn into the icon's own bitmap (pbPokemonIconBitmap makes a fresh one per icon), so it moves,
#   fades and goes with the icon.
# - Summary screen: the same badge under the shiny star on every page that has the star.
# - Options has a "Draft Checks" entry (Show / Hide) that turns both badges off or on for that save; Reborn's PC box
#   menu is a fixed list. Shown by default, so an older save shows them. Only listed while the draft is in force,
#   since that's when there are checks to hide.
# - Battle: a "DRAFTED" banner just under the HP bar of a foe the player can catch whose family they drafted.
module DraftMarks
  ICON_FRAME = 64            # a box icon is its frames side by side, 64x64 each (pbPokemonIconBitmap)

  class << self
    # Whether the player can catch this foe now, by the rule pbThrowPokeBall (Battle.rb) applies: in a wild battle,
    # anything but an SOS ally, a boss with shields left or one not meant to be caught, unless catching is off
    # (No_Catching); in a trainer battle, a Shadow Pokemon once the player has the Snag Machine. Never online.
    def catchable?(battler)
      battle = battler.battle
      return false unless battle.pbIsOpposing?(battler.index) && !DraftRoster.online?(battle)
      return battler.isShadow? && !!($PokemonGlobal && $PokemonGlobal.snagMachine) if battle.opponent
      return false if ($game_switches && $game_switches[:No_Catching]) || battler.issossmon
      !battler.isbossmon || (battler.capturable && battler.shieldCount == 0)
    end

    # Stamps the badge on each frame of an icon bitmap.
    def stamp_icon(bitmap)
      spots = (0...[bitmap.width / ICON_FRAME, 1].max).map do |f|
        [BADGE, f * ICON_FRAME + BOX_BADGE[0], BOX_BADGE[1], 0, 0, -1, -1]
      end
      pbDrawImagePositions(bitmap, spots)
    end
  end

  module BoxIconHook
    def initialize(pokemon, viewport = nil)
      super
      DraftMarks.stamp_icon(bitmap) if bitmap && DraftMarks.badge?(pokemon)
    end
  end

  # Each summary page that draws the shiny star clears the overlay and draws itself whole; the badge goes on after.
  module SummaryHook
    %i[drawPageOne drawPageTwo drawPageThree drawPageFour drawPageFive drawAbilPage drawZMovePage].each do |page|
      define_method(page) do |pokemon, *args|
        ret = super(pokemon, *args)
        if DraftMarks.badge?(pokemon)
          pbDrawImagePositions(@sprites['overlay'].bitmap, [[BADGE, *SUMMARY_BADGE, 0, 0, -1, -1]])
        end
        ret
      end
    end
  end

  # Runs on every HP animation frame: the checks are a few method calls and a bit lookup, and never raise.
  module DataBoxHook
    def refresh(loopstop = false)
      super
      return if @battler.pokemon.nil?
      shown = @battler.effects[:Illusion] || @battler
      return unless DraftMarks.catchable_drafted?(@battler, shown)
      # The HP bar is HPGAUGE_X across from the box's text origin and 6 px tall: the banner sits just under it.
      spot = [BANNER, @spritebaseX + PBScene::HPGAUGE_X, @spritebaseY + PBScene::HPGAUGE_Y + 6, 0, 0, -1, -1]
      pbDrawImagePositions(bitmap, [spot])
    end
  end

  module OptionsHook
    def initOptions
      options = super
      return options unless $PokemonGlobal && DraftRoster.in_force?
      options << EnumOption.new(
        _INTL('Draft Checks'), [_INTL('Show'), _INTL('Hide')],
        proc { DraftMarks.badges_shown? ? 0 : 1 },
        proc { |value| $PokemonGlobal.draft_checks_hidden = (value == 1) },
        'Whether drafted Pokémon show a gold check in the PC and summary.'
      )
    end
  end
end

class PokemonBoxIcon
  prepend DraftMarks::BoxIconHook
end

class PokemonSummaryScene
  prepend DraftMarks::SummaryHook
end

class PokemonDataBox
  prepend DraftMarks::DataBoxHook
end

class PokemonOptionScene
  prepend DraftMarks::OptionsHook
end
