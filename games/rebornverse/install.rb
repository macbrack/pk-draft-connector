# The title menu's "Update Draft Connector" in the Rebornverse engine (Reborn and Rejuvenation; Scripts/Load.rb):
# PokemonLoad#pbStartLoadScreen shows its commands through PokemonLoadScene (core/install.rb, `title_menu`), the
# entry in red as each game shows an update it needs (core/update.rb's notice is red too).
DraftInstall.title_menu('PokemonLoadScene')

module DraftGame
  class << self
    # The files an update writes (core/install.rb), and what to tell the player instead of the usual when it's done
    # (nil): the package's alone, since both games run patch/Mods as it is.
    def install_files(files, _version)
      [files, nil]
    end

    # Reborn Tools' update, when it has one waiting (its own title menu entry, asked here so both updates share one
    # restart). It asks its own question.
    def other_updates
      RebornTools.run if defined?(RebornTools) && RebornTools.respond_to?(:available) && RebornTools.available
    end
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
