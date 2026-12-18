# Rejuvenation's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster).
#
# - PC boxes (and the box screen's party tab): the mark (a gold check on a drafted Pokemon, or a red X on one the
#   player can't use) in the bottom right of each of the player's own Pokemon. Drawn into the icon's own bitmap
#   (pbPokemonIconBitmap makes a fresh one per icon), so it moves, fades and greys out with the icon.
# - Summary screen: the same mark on every page, under the shiny star.
# - The PC box menu has a "Draft Marks" command to pick Checks, Red X, Both or Hide for that save. Both by
#   default, as for a save from before the choice.
# - Battle: a banner under the HP bar of a foe the player can catch (a wild Pokemon, or a trainer's Shadow Pokemon
#   once they can snag it): DRAFTED and, with Red X or Both, UNDRAFTED. On the ordinary databox and on a catchable boss's bar.
#
# Who gets a mark, and the pictures, are shared with Reborn (games/rebornverse/marks.rb); which mark, by the
# player's choice (core/marks.rb).
module DraftMarks
  BANNER_X = 14              # from the databox's text origin, so it lines up under the HP bar
  BANNER_Y = { single: 74, double: 50 }   # just under the bar of battleFoeBoxS / battleFoeBoxD
  BOSS_BANNER = [128, 57]    # under boss_bar's HP bar, right of its hanging art and left of the shield gauge

  class << self
    # A foe the player can catch now, by the battle's own rule (pbCanCatch?: a wild Pokemon, a trainer's Shadow
    # Pokemon once they have the Snag Machine, a boss meant to be caught once its shields are down).
    def catchable?(battler)
      battle = battler.battle
      battle.pbIsOpposing?(battler.index) && battle.pbCanCatch?(battler)
    end

    # Stamps the mark on each animation frame of an icon bitmap (frames side by side, each 64 px plus the
    # base game's aura padding on every side).
    def stamp_icon(bitmap, pic)
      frame = 64 + AURA_SPRITE_OFFSET
      pad = AURA_SPRITE_OFFSET / 2
      spots = (0...(bitmap.width / frame)).map do |f|
        [pic, f * frame + pad + BOX_BADGE[0], pad + BOX_BADGE[1], 0, 0, -1, -1]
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

  # Every summary page adds its status icons through this.
  module SummaryHook
    def pbAddStatus(imagepos)
      super
      pic = DraftMarks.mark_for(@pokemon)
      imagepos.push([pic, *SUMMARY_BADGE, 0, 0, -1, -1]) if pic
    end
  end

  # Runs on every HP animation frame: the checks are a few method calls and a bit lookup, and never raise.
  module DataBoxHook
    def refresh(loopstop = false)
      super
      return if @battler.pokemon.nil?
      shown = @battler.effects[:Illusion] || @battler.effects[:clearDisguise] || @battler
      pic = DraftMarks.banner_for(@battler, shown)
      return unless pic
      x = @spritebaseX - 12 + (@doublebattle ? 8 : 0) + BANNER_X   # the text origin refresh uses for a foe
      y = BANNER_Y[@doublebattle ? :double : :single]
      pbDrawImagePositions(bitmap, [[pic, x, y, 0, 0, -1, -1]])
    end
  end

  # A boss's own bar (PokemonBossBattle.rb).
  module BossBoxHook
    def refresh
      super
      return if @battler.pokemon.nil?
      pic = DraftMarks.banner_for(@battler, @battler)
      pbDrawImagePositions(bitmap, [[pic, *BOSS_BANNER, 0, 0, -1, -1]]) if pic
    end
  end
end

# In the PC box's own menu (Storage_Registry.rb), after Set Default. Only while the draft is in force, since that's
# when there are marks to show. The redraw makes new icons; a Pokemon held on the cursor keeps its old icon, so
# the command waits until it's put down, as Select All does.
MenuHandlers.add(:box_commands_menu, :draft_checks,
  name:      proc { _INTL("Draft Marks") },
  order:     90,
  condition: proc { DraftRoster.in_force? },
  effect:    proc { |screen, _mode|
    if screen.pbHeldPokemon
      screen.pbDisplay(_INTL("Can't change the draft marks while holding a Pokémon."))
    else
      current = DraftMarks::STYLES.index(DraftMarks.style)
      picked = screen.scene.pbShowCommands(_INTL("Which draft marks should the PC show?"),
                                           [_INTL("Checks"), _INTL("Red X"), _INTL("Both"), _INTL("Hide")], current)
      if picked >= 0 && picked != current
        DraftMarks.style = DraftMarks::STYLES[picked]
        screen.scene.pbHardRefresh
      end
    end
  }
)

class PokemonBoxIcon
  prepend DraftMarks::BoxIconHook
end

class PokemonSummaryScene
  prepend DraftMarks::SummaryHook
end

class PokemonDataBox
  prepend DraftMarks::DataBoxHook
end

class BossPokemonDataBox
  prepend DraftMarks::BossBoxHook
end
