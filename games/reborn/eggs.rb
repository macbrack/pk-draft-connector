# Draft eggs on Reborn (core/eggs.rb): the abandoned and gifted eggs AllGen's choosemegg code lets the player choose
# from (patch/Mods/PBStuff.rb's PBStuff::MEGG_POOLS: Onyx, Jasper (the Mystery Egg), Obsidia Slums, Malchous Forest and
# Chrysolia, each a game variable and its choices [value, name, species, form]). The egg's event (patch/Data maps 085,
# 118, 132, 133, 250) asks mEggPicker (AllGen Reborn.rb) with the code on, which shows the names through
# Kernel.pbMessage and keeps the choice in the egg's variable; with the code off it leaves the variable as a roll made
# when the save began (map 038). Either way the event then makes the egg the variable names, with its own moves.
#
# So the list is marked inside mEggPicker, and the guarantee puts the egg pick's value in the variable as the egg's
# event starts (Interpreter#setup), before anything reads it: the event itself makes the egg, as it always does. With
# the code on, the player's choice replaces it.
module DraftEggs
  class << self
    def pools
      defined?(PBStuff::MEGG_POOLS) ? PBStuff::MEGG_POOLS : {}
    end

    # An egg's choices as [[dex number, form]...], in its own order (nil for a species the game lacks).
    def choices_of(pool)
      pool[:choices].map do |c|
        form = c[3].to_i
        data = $cache.respond_to?(:pkmn) ? $cache.pkmn[c[2], form] : nil
        [data.respond_to?(:dexnum) ? data.dexnum : nil, form]
      end
    end

    # The egg an event's commands offer: the pool its mEggPicker call names, nil for an event without one.
    def egg_in(list)
      return nil unless list.is_a?(Array)
      list.each do |command|
        next unless command.respond_to?(:code) && command.code == 355
        text = command.parameters[0]
        next unless text.is_a?(String) && text.include?('mEggPicker(:')
        found = text[/mEggPicker\(:(\w+)/, 1]
        return found.to_sym if found
      end
      nil
    end

    # An event starts (Interpreter#setup): one that gives an egg the player drafted from gets their egg pick, where
    # the draft says so.
    def before_event(list)
      return unless hatch?
      pool = pools[egg_in(list)]
      return unless pool.is_a?(Hash) && pool[:choices] && pool[:var]
      i = pick_in(choices_of(pool))
      $game_variables[pool[:var]] = pool[:choices][i][0] if i
    rescue StandardError
      nil
    end

    # The list mEggPicker is about to show for the egg `id`.
    def picker_for(id)
      pool = pools[id]
      return nil unless pool.is_a?(Hash) && pool[:choices]
      [pool[:choices].map { |c| c[1] }, choices_of(pool)]
    rescue StandardError
      nil
    end
  end
end

DraftHook.around('Object', :mEggPicker, :eggs) do |game, id, *rest|
  names, choices = DraftEggs.picker_for(id)
  next game.call(id, *rest) if names.nil?
  DraftEggs.choosing(names, choices) { game.call(id, *rest) }
end

# Kernel.pbMessage(message, commands = nil, cmdIfCancel = 0, skin = nil, defaultCmd = 0, tts: true): only the egg list
# changes, its commands and default; every other message goes on as it came.
DraftHook.around('Kernel', :pbMessage, :eggs, singleton: true) do |game, message, *rest, **opts, &blk|
  picker = DraftEggs.picker
  if picker && rest[0].is_a?(Array) && rest[0] == picker[:names]
    rest = [picker[:shown], rest.fetch(1, 0), rest[2], picker[:start] || rest.fetch(3, 0)]
  end
  game.call(message, *rest, **opts, &blk)
end

DraftHook.around('Window_CommandPokemon', :drawItem, :eggs) do |game, index, count, rect|
  game.call(index, count, rect)
  DraftEggs.draw_mark(self, index, rect) if DraftEggs.picker
end

DraftHook.around('Interpreter', :setup, :eggs) do |game, list, *rest|
  game.call(list, *rest)
  DraftEggs.before_event(list)
end
