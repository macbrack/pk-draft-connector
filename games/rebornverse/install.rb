# The title menu's "Update Draft Connector" in the Rebornverse engine (Reborn and Rejuvenation; Scripts/Load.rb):
# shown while the draft bot offers a newer connector (core/install.rb), just above "New Game", as each game shows its
# own updates near the top, in red as each game shows an update it needs (core/update.rb's notice is red too).
#
# PokemonLoad#pbStartLoadScreen builds its commands (Rejuvenation also an id per command) and then works out what a
# choice means from its own numbering. So the game's lists are never changed: the scene is shown a copy with the
# entry in it, and pbChoose, asked with the game's list, picks from the copy and answers in the game's numbering. The
# entry itself runs the update and stays on the menu.
DraftHook.around('PokemonLoadScene', :pbStartScene, :install) do |game, commands, second, *rest|
  @draft_menu = nil
  version = DraftInstall.available
  if version && commands.is_a?(Array)
    at = commands.index(_INTL("New Game")) || commands.length
    shown = commands.dup.insert(at, DraftInstall.menu_entry = _INTL("Update Draft Connector: {1}", version))
    second = second.dup.insert(at, :DraftConnector) if second.is_a?(Array)   # Rejuvenation's ids
    @draft_menu = [commands, shown, at]
    commands = shown
  end
  game.call(commands, second, *rest)
end

DraftHook.around('PokemonLoadScene', :pbChoose, :install) do |game, commands, *rest|
  menu = @draft_menu
  return game.call(commands, *rest) unless menu && commands.equal?(menu[0])
  loop do
    index = game.call(menu[1], *rest)
    return index > menu[2] ? index - 1 : index unless index == menu[2]
    DraftInstall.run
  end
end

# The entry's panel, in the red each game gives its own update that matters: Rejuvenation's MAJOR_COLOR ("Updates:
# Major update"), which its panel draws a title in when given @colors; Reborn's "Major update" red, which its panel
# picks only by the title's first words, so the entry's title is drawn again over the game's plain one (its
# background and text as the game's own refresh draws a panel that isn't Continue).
DraftHook.around('PokemonLoadPanel', :refresh, :install) do |game|
  entry = DraftInstall.menu_entry
  return game.call unless entry && @title == entry
  if self.class.const_defined?(:MAJOR_COLOR)
    @colors = self.class::MAJOR_COLOR
    return game.call
  end
  redraw = @refreshBitmap && !@refreshing
  result = game.call
  if redraw && @bgbitmap && self.bitmap && !self.bitmap.disposed?
    self.bitmap.clear
    self.bitmap.blt(0, 0, @bgbitmap.bitmap, Rect.new(0, 111 * 2 * 2 + (@selected ? 23 * 2 : 0), @bgbitmap.width, 23 * 2))
    pbDrawTextPositions(self.bitmap, [[@title, 16 * 2, 4 * 2, 0, Color.new(240, 72, 88), Color.new(100, 40, 40)]])
  end
  result
end
