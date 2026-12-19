# The title menu's "Update Draft Connector" in the Rebornverse engine (Reborn and Rejuvenation; Scripts/Load.rb):
# shown while the draft bot offers a newer connector (core/install.rb), just above "New Game", as each game shows its
# own updates near the top.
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
    shown = commands.dup.insert(at, _INTL("Update Draft Connector: {1}", version))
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
