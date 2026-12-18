# Reborn's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster). Who gets a
# mark, and the pictures, are shared with Rejuvenation (games/rebornverse/marks.rb); which mark, by the player's
# choice (core/marks.rb).
#
# - PC boxes (and the box screen's party tab): the mark (a gold check on a drafted Pokemon, or a red X on one the
#   player can't use) in the bottom right of each of the player's own Pokemon. Drawn into the icon's own bitmap
#   (pbPokemonIconBitmap makes a fresh one per icon), so it moves, fades and goes with the icon.
# - Summary screen: the same mark under the shiny star on every page that has the star.
# - Options has a "Draft Checks" entry (Checks / Red X / Both / Hide) for that save; Reborn's PC box menu is a fixed list.
#   Both by default, as for a save from before the choice. Only listed while the draft is in force, since that's when there
#   are marks to show.
# - Battle: a banner just under the HP bar of a foe the player can catch: DRAFTED and, with Red X or Both, UNDRAFTED.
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

    # Stamps the mark on each frame of an icon bitmap.
    def stamp_icon(bitmap, pic)
      spots = (0...[bitmap.width / ICON_FRAME, 1].max).map do |f|
        [pic, f * ICON_FRAME + BOX_BADGE[0], BOX_BADGE[1], 0, 0, -1, -1]
      end
      pbDrawImagePositions(bitmap, spots)
    end
  end

  module BoxIconHook
    def initialize(pokemon, viewport = nil)
      super
      pic = bitmap && DraftMarks.mark_for(pokemon)
      DraftMarks.stamp_icon(bitmap, pic) if pic
    end
  end

  # Each summary page that draws the shiny star clears the overlay and draws itself whole; the mark goes on after.
  module SummaryHook
    %i[drawPageOne drawPageTwo drawPageThree drawPageFour drawPageFive drawAbilPage drawZMovePage].each do |page|
      define_method(page) do |pokemon, *args|
        ret = super(pokemon, *args)
        pic = DraftMarks.mark_for(pokemon)
        pbDrawImagePositions(@sprites['overlay'].bitmap, [[pic, *SUMMARY_BADGE, 0, 0, -1, -1]]) if pic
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
      pic = DraftMarks.banner_for(@battler, shown)
      return unless pic
      # The HP bar is HPGAUGE_X across from the box's text origin and 6 px tall: the banner sits just under it.
      spot = [pic, @spritebaseX + PBScene::HPGAUGE_X, @spritebaseY + PBScene::HPGAUGE_Y + 6, 0, 0, -1, -1]
      pbDrawImagePositions(bitmap, [spot])
    end
  end

  # Wrapped by alias, not prepend: AllGen's "Split Mega and Gigantamax" mod aliases initOptions itself, and an alias
  # taken over a prepended hook finds the hook, which calls back into that mod: endless recursion (stack level too deep).
  module OptionsHook
    def draft_initOptions
      options = draft_original_initOptions
      return options unless $PokemonGlobal && DraftRoster.in_force?
      options << EnumOption.new(
        _INTL('Draft Checks'), [_INTL('Checks'), _INTL('Red X'), _INTL('Both'), _INTL('Hide')],
        proc { DraftMarks::STYLES.index(DraftMarks.style) },
        proc { |value| DraftMarks.style = DraftMarks::STYLES[value] },
        _INTL(DraftMarks::OPTION_HELP)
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
  include DraftMarks::OptionsHook
  if method_defined?(:initOptions) && !method_defined?(:draft_original_initOptions)
    alias_method :draft_original_initOptions, :initOptions
    alias_method :initOptions, :draft_initOptions
  end
end
