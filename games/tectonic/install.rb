# The title menu's "Update Draft Connector" in Pokemon Tectonic (Chasm Multiple Save's PokemonLoadScreen.rb and
# PokemonLoad_Scene.rb: the same commands and pbChoose as the Rebornverse games; core/install.rb, `title_menu`).
DraftInstall.title_menu('PokemonLoad_Scene')

module DraftGame
  class << self
    # The files an update writes (core/install.rb), and what to tell the player instead of the usual when it's done
    # (nil): the package's, and the connector's entry in Data/PluginScripts.rxdata. The game runs its plugins from
    # that file and rebuilds it from Plugins/ only when started in Debug mode, so the entry is rebuilt here as
    # PluginManager.compilePlugins would (the same name, the meta it was compiled with at the new version, each script
    # deflated), every other plugin left as it was: the game then starts on the new version however it's started.
    # Where the compiled plugins can't be read or don't hold the connector, the package goes in alone and the player
    # is told to start once with Debug Game.bat, which compiles it.
    def install_files(files, version)
      scripts = files.select { |path, _| path.start_with?(PLUGIN_DIR) && path.end_with?('.rb') }
      return [files, nil] if scripts.empty?
      plugins = File.open(COMPILED, 'rb') { |f| Marshal.load(f) }
      at = plugins.is_a?(Array) ? plugins.index { |p| p.is_a?(Array) && p[0] == PLUGIN && p[1].is_a?(Hash) } : nil
      return [files, debug_start(version)] if at.nil?
      meta = plugins[at][1].merge(version: version)
      compiled = scripts.map { |path, bytes| [path.delete_prefix(PLUGIN_DIR), Zlib::Deflate.deflate(bytes)] }
      plugins[at] = [PLUGIN, meta, compiled]
      [files + [[COMPILED, Marshal.dump(plugins)]], nil]
    rescue StandardError, TypeError, ArgumentError
      [files, debug_start(version)]
    end

    # Tectonic has no other updater on its title screen.
    def other_updates; end

    def debug_start(version)
      _INTL("The Pokémon Draft Connector is now {1}. The game will close: start it once with Debug Game.bat to " \
            "load it, then play as usual.", version)
    end
  end
end

# The entry's panel in the red the game draws a girl's name in on Continue (PokemonLoadPanel's FEMALETEXTCOLOR and
# its shadow, the only red its title screen has), over the game's own background as its refresh draws a panel that
# isn't Continue.
DraftHook.around('PokemonLoadPanel', :refresh, :install) do |game|
  entry = DraftInstall.menu_entry
  redraw = entry && @title == entry && @refreshBitmap && !@refreshing && !@isContinue
  result = game.call
  if redraw && @bgbitmap && bitmap && !bitmap.disposed?
    bitmap.clear
    bitmap.blt(0, 0, @bgbitmap.bitmap, Rect.new(0, 111 * 2 * 2 + (@selected ? 23 * 2 : 0), @bgbitmap.width, 23 * 2))
    pbDrawTextPositions(bitmap, [[@title, 16 * 2, 1 * 2, 0, Color.new(240, 72, 88), Color.new(160, 64, 64)]])
  end
  result
end
