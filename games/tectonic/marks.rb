# Tectonic's draft marks: shows which Pokemon the player's draft lets them use (the roster: DraftRoster).
#
# - PC boxes: the mark (a gold check on a drafted Pokemon, or a red X on one the player can't use) in the bottom
#   right of each of the player's own Pokemon. Box icons share the game's cached icon picture, so a marked icon gets
#   its own copy to draw on (it moves, fades and greys out with the icon, and goes when the icon does).
# - Summary screen: the same mark on every page, under the shiny star.
# - Options > User Interface Options > "Draft Checks" (Checks / Red X / Both / Hide) for that save (the PC box menu,
#   where Rejuvenation has it, is a fixed list in Tectonic). Both by default, as for an older save. Which mark
#   each choice gives: core/marks.rb.
# - Battle: the mark right of the level of a wild foe: the gold check on one whose family the player drafted, or
#   with Red X or Both, the red X on one whose family they didn't. Only wild battles: the game lets the player catch nothing
#   in a trainer battle or an Avatar battle. Tectonic's databoxes have no room for Rejuvenation's banners, and the
#   mark reads the same as the one in the PC.
#
# Shows nothing while the draft isn't in force (DraftRoster.in_force?: no link or an empty roster), so a save without
# a draft looks as before. Eggs are never marked. Only the player's own Pokemon are marked (their party, a lent team
# excluded: DraftRoster.own, and their PC), never someone else's shown in a summary.
module DraftMarks
  ICON_FRAME = 64            # a box icon is its frames side by side, 64x64 each
  BOX_BADGE = [42, 44]       # mark in a box icon's frame: bottom right, clear of the next icon
  SUMMARY_BADGE = [4, 158]   # under the shiny star (2, 134), in the strip left of the Pokemon's picture
  LEVEL_X = 162              # where the databox draws the level's digits (from its text origin), 16 px each
  BATTLE_BADGE_Y = 16        # the level's row

  class << self
    # The mark on a box icon or summary page (BADGE, CROSS or nil): the player's own Pokemon only.
    def mark_for(pkmn)
      return nil if pkmn.nil? || !DraftRoster.in_force? || pkmn.egg?
      pic = mark(DraftRoster.drafted?(DraftGame.species_number(pkmn.species), pkmn.form))
      pic && own?(pkmn) ? pic : nil
    end

    # In the player's party (a lent team isn't theirs: DraftRoster.own) or their PC.
    def own?(pkmn)
      return false if $Trainer.nil?
      return true if DraftRoster.own($Trainer.party).any? { |p| p.equal?(pkmn) }
      !$PokemonStorage.nil? && $PokemonStorage.boxes.any? { |box| box.pokemon.any? { |p| p.equal?(pkmn) } }
    end

    # The mark on a foe the player could catch (a wild battle with no Avatar), or nil, by the species the databox
    # shows (an Illusion's disguise, as the owned ball does).
    def battle_mark_for(battler)
      return nil unless DraftRoster.in_force? && battler.opposes?(0)
      battle = battler.battle
      return nil if battle.trainerBattle? || (battle.respond_to?(:bossBattle?) && battle.bossBattle?)
      shown = battler.respond_to?(:displaySpecies)   # Chasm Battle's Battler_Properties: displaySpecies, displayForm
      species = shown ? battler.displaySpecies : battler.species
      form = shown && battler.respond_to?(:displayForm) ? battler.displayForm : nil
      battle_mark(DraftRoster.drafted?(DraftGame.species_number(species), form))
    end

    # Stamps the mark on each frame of an icon bitmap.
    def stamp_icon(bitmap, pic)
      spots = (0...[bitmap.width / ICON_FRAME, 1].max).map do |f|
        [pic, f * ICON_FRAME + BOX_BADGE[0], BOX_BADGE[1], 0, 0, -1, -1]
      end
      pbDrawImagePositions(bitmap, spots)
    end
  end
end

# The icon's picture is the game's cached one: a marked icon draws on its own copy instead (IconSprite disposes it
# with the icon, as it would the cached one). Setting a sprite's bitmap resets the part it shows to the whole picture,
# so the frame the game picked is put back.
DraftHook.around('PokemonBoxIcon', :refresh, :marks) do |game|
  game.call
  pic = @_iconbitmap && DraftMarks.mark_for(@pokemon)
  return unless pic
  shared = @_iconbitmap
  @_iconbitmap = shared.copy
  shared.dispose
  frame = Rect.new(src_rect.x, src_rect.y, src_rect.width, src_rect.height)
  self.bitmap = @_iconbitmap.bitmap
  self.src_rect = frame
  DraftMarks.stamp_icon(bitmap, pic)
end

DraftHook.around('PokemonSummary_Scene', :drawPage, :marks) do |game, page|
  game.call(page)
  pic = DraftMarks.mark_for(@pokemon)
  pbDrawImagePositions(@sprites['overlay'].bitmap, [[pic, *DraftMarks::SUMMARY_BADGE, 0, 0, -1, -1]]) if pic
end

# Runs on every refresh of a databox: a few method calls and a bit lookup, and never raises.
DraftHook.around('PokemonDataBox', :refresh, :marks) do |game|
  game.call
  return if @battler.nil? || @battler.pokemon.nil?
  pic = DraftMarks.battle_mark_for(@battler)
  return unless pic
  x = @spriteBaseX + DraftMarks::LEVEL_X + 16 * @battler.level.to_s.length + 2
  pbDrawImagePositions(bitmap, [[pic, x, DraftMarks::BATTLE_BADGE_Y, 0, 0, -1, -1]])
end

DraftHook.around('PokemonOption_Scene_UserInterface', :pbAddOnOptions, :marks) do |game, options|
  options = game.call(options)
  return options unless $PokemonGlobal && DraftRoster.in_force?
  options << EnumOption.new(
    _INTL('Draft Checks'),
    _INTL(DraftMarks::OPTION_HELP),
    [_INTL('Checks'), _INTL('Red X'), _INTL('Both'), _INTL('Hide')],
    proc { DraftMarks::STYLES.index(DraftMarks.style) },
    proc { |value| DraftMarks.style = DraftMarks::STYLES[value] }
  )
end

# Opening the party or the PC reads the roster at once (DraftRoster.soon), so the marks there follow a pick or trade
# made a moment ago (Chasm Graphics and UI: Party.rb, PokemonStorageScreen.rb).
DraftHook.around('PokemonPartyScreen', :pbPokemonScreen, :roster) do |game, *args|
  DraftRoster.soon
  game.call(*args)
end

DraftHook.around('PokemonStorageScreen', :pbStartScreen, :roster) do |game, *args|
  DraftRoster.soon
  game.call(*args)
end
