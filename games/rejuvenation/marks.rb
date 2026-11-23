# Rejuvenation's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster).
#
# - PC boxes (and the box screen's party tab): a gold check badge in the bottom right of each of the player's own
#   drafted Pokemon. Drawn into the icon's own bitmap (pbPokemonIconBitmap makes a fresh one per icon), so it moves,
#   fades and greys out with the icon.
# - Summary screen: the same badge on every page, under the shiny star, for the player's own drafted Pokemon.
# - The PC box menu has a "Hide Draft Checks" / "Show Draft Checks" command that turns both badges off or on for
#   that save. They're on by default, so an older save shows them.
# - Battle: a "DRAFTED" banner under the HP bar of a foe the player can catch whose family they drafted (a wild
#   Pokemon, or a trainer's Shadow Pokemon once they can snag it), on the ordinary databox and on a catchable boss's
#   bar.
#
# Shows nothing while the draft isn't in force (DraftRoster.in_force?: no link, an empty roster, or the player
# playing another character), so a save without a draft looks as before. Eggs are never marked. Only the player's
# own Pokemon are marked (their party, a lent team excluded: DraftRoster.own, and their PC), never someone else's shown in a summary.
module DraftMarks
  BADGE = 'Graphics/Pictures/Draft/badge'     # 14x14
  BANNER = 'Graphics/Pictures/Draft/banner'   # 57x14
  BOX_BADGE = [42, 44]       # badge in a box icon's 64x64 frame: bottom right, clear of the next icon
  SUMMARY_BADGE = [4, 158]   # under the shiny star (2, 134), in the strip left of the Pokemon's picture
  BANNER_X = 14              # from the databox's text origin, so it lines up under the HP bar
  BANNER_Y = { single: 74, double: 50 }   # just under the bar of battleFoeBoxS / battleFoeBoxD
  BOSS_BANNER = [128, 57]    # under boss_bar's HP bar, right of its hanging art and left of the shield gauge

  class << self
    # The check badge on a box icon or summary page: the player's own drafted Pokemon, unless they hid the checks.
    def badge?(pkmn)
      badges_shown? && own_drafted?(pkmn)
    end

    # Saved with the game in $PokemonGlobal. A save from before this option has nil there: shown.
    def badges_shown?
      !($PokemonGlobal && $PokemonGlobal.draft_checks_hidden)
    end

    def toggle_badges
      $PokemonGlobal.draft_checks_hidden = badges_shown?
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

    # A foe the player can catch now, by the battle's own rule (pbCanCatch?: a wild Pokemon, a trainer's Shadow
    # Pokemon once they have the Snag Machine, a boss meant to be caught once its shields are down), whose family
    # is drafted. `shown` is who the databox shows: Illusion's disguise, like the owned ball does.
    def catchable_drafted?(battler, shown)
      return false unless DraftRoster.in_force?
      battle = battler.battle
      return false unless battle.pbIsOpposing?(battler.index) && battle.pbCanCatch?(battler)
      pkmn = shown.pokemon
      !pkmn.nil? && DraftRoster.drafted?(pkmn.dexnum)
    end

    # Stamps the badge on each animation frame of an icon bitmap (frames side by side, each 64 px plus the
    # base game's aura padding on every side).
    def stamp_icon(bitmap)
      frame = 64 + AURA_SPRITE_OFFSET
      pad = AURA_SPRITE_OFFSET / 2
      spots = (0...(bitmap.width / frame)).map do |f|
        [BADGE, f * frame + pad + BOX_BADGE[0], pad + BOX_BADGE[1], 0, 0, -1, -1]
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

  # Every summary page adds its status icons through this.
  module SummaryHook
    def pbAddStatus(imagepos)
      super
      imagepos.push([BADGE, *SUMMARY_BADGE, 0, 0, -1, -1]) if DraftMarks.badge?(@pokemon)
    end
  end

  # Runs on every HP animation frame: the checks are a few method calls and a bit lookup, and never raise.
  module DataBoxHook
    def refresh(loopstop = false)
      super
      return if @battler.pokemon.nil?
      shown = @battler.effects[:Illusion] || @battler.effects[:clearDisguise] || @battler
      return unless DraftMarks.catchable_drafted?(@battler, shown)
      x = @spritebaseX - 12 + (@doublebattle ? 8 : 0) + BANNER_X   # the text origin refresh uses for a foe
      y = BANNER_Y[@doublebattle ? :double : :single]
      pbDrawImagePositions(bitmap, [[BANNER, x, y, 0, 0, -1, -1]])
    end
  end

  # A boss's own bar (PokemonBossBattle.rb).
  module BossBoxHook
    def refresh
      super
      return if @battler.pokemon.nil? || !DraftMarks.catchable_drafted?(@battler, @battler)
      pbDrawImagePositions(bitmap, [[BANNER, *BOSS_BANNER, 0, 0, -1, -1]])
    end
  end
end

class PokemonGlobalMetadata
  attr_accessor :draft_checks_hidden
end

# In the PC box's own menu (Storage_Registry.rb), after Set Default. Only while the draft is in force, since that's
# when there are checks to hide. The redraw makes new icons; a Pokemon held on the cursor keeps its old icon, so
# the command waits until it's put down, as Select All does.
MenuHandlers.add(:box_commands_menu, :draft_checks,
  name:      proc { DraftMarks.badges_shown? ? _INTL("Hide Draft Checks") : _INTL("Show Draft Checks") },
  order:     90,
  condition: proc { DraftRoster.in_force? },
  effect:    proc { |screen, _mode|
    if screen.pbHeldPokemon
      screen.pbDisplay(_INTL("Can't change the draft checks while holding a Pokémon."))
    else
      DraftMarks.toggle_badges
      screen.scene.pbHardRefresh
      screen.pbDisplay(DraftMarks.badges_shown? ? _INTL("Draft checks are shown.") : _INTL("Draft checks are hidden."))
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
