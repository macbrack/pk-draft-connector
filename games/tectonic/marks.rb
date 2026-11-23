# Tectonic's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster).
#
# - PC boxes: a gold check badge in the bottom right of each of the player's own drafted Pokemon. Box icons share the
#   game's cached icon picture, so a marked icon gets its own copy to draw on (it moves, fades and greys out with the
#   icon, and goes when the icon does).
# - Summary screen: the same badge on every page, under the shiny star.
# - Options > User Interface Options > "Draft Checks" (Show / Hide) turns both badges off or on for that save (the
#   PC box menu, where Rejuvenation has it, is a fixed list in Tectonic). Shown by default, so an older save shows
#   them.
# - Battle: the same badge right of the level of a wild foe whose family the player drafted. Only wild battles: the
#   game lets the player catch nothing in a trainer battle or an Avatar battle. Tectonic's databoxes have no room
#   for Rejuvenation's DRAFTED banner, and the badge reads the same as the one in the PC.
#
# Shows nothing while the draft isn't in force (DraftRoster.in_force?: no link or an empty roster), so a save without
# a draft looks as before. Eggs are never marked. Only the player's own Pokemon are marked (their party, a lent team
# excluded: DraftRoster.own, and their PC), never someone else's shown in a summary.
module DraftMarks
  BADGE = 'Graphics/Pictures/Draft/badge'   # 14x14
  ICON_FRAME = 64            # a box icon is its frames side by side, 64x64 each
  BOX_BADGE = [42, 44]       # badge in a box icon's frame: bottom right, clear of the next icon
  SUMMARY_BADGE = [4, 158]   # under the shiny star (2, 134), in the strip left of the Pokemon's picture
  LEVEL_X = 162              # where the databox draws the level's digits (from its text origin), 16 px each
  BATTLE_BADGE_Y = 16        # the level's row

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
      return false if pkmn.nil? || !DraftRoster.in_force? || pkmn.egg?
      DraftRoster.drafted?(DraftGame.species_number(pkmn.species)) && own?(pkmn)
    end

    # In the player's party (a lent team isn't theirs: DraftRoster.own) or their PC.
    def own?(pkmn)
      return false if $Trainer.nil?
      return true if DraftRoster.own($Trainer.party).any? { |p| p.equal?(pkmn) }
      !$PokemonStorage.nil? && $PokemonStorage.boxes.any? { |box| box.pokemon.any? { |p| p.equal?(pkmn) } }
    end

    # A foe the player could catch (a wild battle with no Avatar) whose family is drafted, by the species the
    # databox shows (an Illusion's disguise, as the owned ball does).
    def catchable_drafted?(battler)
      return false unless DraftRoster.in_force? && battler.opposes?(0)
      battle = battler.battle
      return false if battle.trainerBattle? || (battle.respond_to?(:bossBattle?) && battle.bossBattle?)
      species = battler.respond_to?(:displaySpecies) ? battler.displaySpecies : battler.species
      DraftRoster.drafted?(DraftGame.species_number(species))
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
    # The icon's picture is the game's cached one: a marked icon draws on its own copy instead (IconSprite disposes
    # it with the icon, as it would the cached one). Setting a sprite's bitmap resets the part it shows to the whole
    # picture, so the frame the game picked is put back.
    def refresh
      super
      return unless @_iconbitmap && DraftMarks.badge?(@pokemon)
      shared = @_iconbitmap
      @_iconbitmap = shared.copy
      shared.dispose
      frame = Rect.new(src_rect.x, src_rect.y, src_rect.width, src_rect.height)
      self.bitmap = @_iconbitmap.bitmap
      self.src_rect = frame
      DraftMarks.stamp_icon(bitmap)
    end
  end

  module SummaryHook
    def drawPage(page)
      super
      return if @pokemon.egg? || !DraftMarks.badge?(@pokemon)
      pbDrawImagePositions(@sprites['overlay'].bitmap, [[BADGE, *SUMMARY_BADGE, 0, 0, -1, -1]])
    end
  end

  # Runs on every refresh of a databox: a few method calls and a bit lookup, and never raises.
  module DataBoxHook
    def refresh
      super
      return if @battler.nil? || @battler.pokemon.nil? || !DraftMarks.catchable_drafted?(@battler)
      x = @spriteBaseX + LEVEL_X + 16 * @battler.level.to_s.length + 2
      pbDrawImagePositions(bitmap, [[BADGE, x, BATTLE_BADGE_Y, 0, 0, -1, -1]])
    end
  end

  module OptionsHook
    def pbAddOnOptions(options)
      options = super
      return options unless $PokemonGlobal && DraftRoster.in_force?
      options << EnumOption.new(
        _INTL('Draft Checks'),
        _INTL('Whether drafted Pokémon show a gold check in the PC and summary.'),
        [_INTL('Show'), _INTL('Hide')],
        proc { DraftMarks.badges_shown? ? 0 : 1 },
        proc { |value| $PokemonGlobal.draft_checks_hidden = (value == 1) }
      )
    end
  end
end

class PokemonGlobalMetadata
  attr_accessor :draft_checks_hidden
end

class PokemonBoxIcon
  prepend DraftMarks::BoxIconHook
end

class PokemonSummary_Scene
  prepend DraftMarks::SummaryHook
end

class PokemonDataBox
  prepend DraftMarks::DataBoxHook
end

class PokemonOption_Scene_UserInterface
  prepend DraftMarks::OptionsHook
end
