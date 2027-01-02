# Fair play in Pokemon Tectonic: what DraftWatch (core/watch.rb) reads from the game, and where it hooks in. Every name
# here is the game's own (Essentials v19.1's Game.save and Game.load; the Chasm plugins' Pokemon.rb, Debug_Menus.rb,
# PokemonDebugMixin.rb, Trading.rb and Cable Club's CableClub.do_trade).
#
# Tectonic has no difficulty setting or codes, so it reports none. Installing the connector means starting the game
# once in debug mode (Debug Game.bat), which compiles its plugins: a launch that compiled them is a setup run, and the
# bot doesn't count its debug mode against the player (using the debug menu still counts).
module DraftGame
  LAUNCHED = Time.now   # the plugins load as the game starts

  class << self
    def debug?
      !!$DEBUG
    end

    # Whether this launch compiled the plugins (Data/PluginScripts.rxdata written as the game started).
    def setup_run?
      return @setup_run unless @setup_run.nil?
      file = COMPILED
      @setup_run = debug? && File.file?(file) && (LAUNCHED - File.mtime(file)).abs < 120
    end

    def connector_version
      defined?(DRAFT_CONNECTOR_VERSION) ? DRAFT_CONNECTOR_VERSION : nil
    end

    def game_version
      defined?(Settings::GAME_VERSION) ? Settings::GAME_VERSION : nil
    end

    def fair_settings
      { 'difficulty' => nil, 'codes' => [] }
    end

    def code_packs
      {}
    end

    # How a battle shares Mega Evolution and Gigantamax (Reborn's `mega_slots`): Tectonic has neither, so nothing is said.
    def mega_slots
      nil
    end

    # Mod packs whose settings a draft can limit (core/limits.rb): none known for Tectonic.
    def pack_settings
      {}
    end

    # Every Pokemon the player holds: the party, every box (donation boxes too) and the day care, eggs included.
    def held
      return [] unless ready?
      care = $PokemonGlobal.respond_to?(:day_care) ? $PokemonGlobal.day_care : nil
      cared = care.respond_to?(:slots) ? care.slots.map { |s| s.respond_to?(:pokemon) ? s.pokemon : nil }.compact : []
      $Trainer.party.compact + $PokemonStorage.boxes.flat_map { |box| box.pokemon.compact } + cared
    end

    def mon_id(pkmn)
      pkmn.respond_to?(:personalID) ? pkmn.personalID : nil
    end

    def mon_digest(pkmn)
      moves = pkmn.respond_to?(:moves) && pkmn.moves ? pkmn.moves.compact.map { |m| m.respond_to?(:id) ? m.id : m.to_s } : []
      owner = pkmn.respond_to?(:owner) && pkmn.owner.respond_to?(:id) ? pkmn.owner.id : nil
      item = pkmn.respond_to?(:item_id) ? pkmn.item_id : nil
      [pkmn.personalID, pkmn.species, pkmn.form, pkmn.exp, pkmn.iv, pkmn.ev, moves, item, owner]
    end

    def money
      $Trainer.respond_to?(:money) ? $Trainer.money : 0
    end

    # ---- the baseline (DraftWatch.baseline) ----

    # Where the player's Pokemon are kept, each place with its Pokemon: the party, each box that holds any (donation
    # boxes too, by the name the box has), the day care.
    def places
      return [] unless ready?
      out = [['Party', $Trainer.party.compact]]
      $PokemonStorage.boxes.each_with_index do |box, i|
        mons = box.pokemon.compact
        out << [box.respond_to?(:name) && !box.name.to_s.empty? ? box.name.to_s : "Box #{i + 1}", mons] unless mons.empty?
      end
      care = $PokemonGlobal.respond_to?(:day_care) ? $PokemonGlobal.day_care : nil
      cared = care.respond_to?(:slots) ? care.slots.map { |s| s.respond_to?(:pokemon) ? s.pokemon : nil }.compact : []
      out << ['Day care', cared] unless cared.empty?
      out
    end

    STATS = %i[HP ATTACK DEFENSE SPECIAL_ATTACK SPECIAL_DEFENSE SPEED].freeze

    # One Pokemon in detail (the Chasm plugins' Pokemon.rb): its nickname, nature, ability, held items (it can hold
    # more than one), moves, EVs and stats; Tectonic has no IVs. The game's data (natures, abilities, items, moves) give
    # their names. And who it is: its personal ID and its original trainer (Pokemon::Owner) by name and 32-bit ID
    # (`pid`, `ot`, `tid`), which no trade or evolution changes.
    def mon_detail(pkmn)
      six = ->(v) { v.is_a?(Hash) ? STATS.map { |s| v[s].to_i } : nil }
      moves = pkmn.respond_to?(:moves) && pkmn.moves ? pkmn.moves.compact : []
      { 'n' => pkmn.respond_to?(:name) ? pkmn.name.to_s : nil,
        'nature' => pkmn.respond_to?(:nature) ? named(pkmn.nature) : nil,
        'ability' => pkmn.respond_to?(:ability) ? named(pkmn.ability) : nil,
        'item' => pkmn.respond_to?(:items) && !pkmn.items.empty? ? pkmn.items.map { |i| item_name(i) }.join(', ') : nil,
        'moves' => moves.map { |m| named(m) }.compact,
        'iv' => pkmn.respond_to?(:iv) ? six.(pkmn.iv) : nil, 'ev' => pkmn.respond_to?(:ev) ? six.(pkmn.ev) : nil,
        'stats' => %i[totalhp attack defense spatk spdef speed].map { |m| pkmn.respond_to?(m) ? pkmn.send(m).to_i : 0 },
        'shiny' => shiny?(pkmn), 'egg' => egg?(pkmn) }
        .merge(identity(pkmn))
    end

    def identity(pkmn)
      owner = pkmn.respond_to?(:owner) ? pkmn.owner : nil
      pid = pkmn.respond_to?(:personalID) ? pkmn.personalID : nil
      tid = owner.respond_to?(:id) ? owner.id : nil
      { 'pid' => pid.is_a?(Integer) ? pid : nil, 'ot' => owner.respond_to?(:name) ? owner.name.to_s[0, 40] : nil,
        'tid' => tid.is_a?(Integer) ? tid : nil }
    end

    # What the player can teach now (DraftTracker.learnable): the move of each TM and HM in the bag (GameData::Item's
    # is_machine? and move). Tectonic's tutors and relearner aren't read.
    def learnable
      bag = $PokemonBag
      return {} unless defined?(GameData::Item) && bag.respond_to?(:pockets) && bag.pockets
      tms = bag.pockets.compact.flatten(1).select { |e| e.is_a?(Array) && e[1].to_i > 0 }.map do |item, _|
        data = GameData::Item.try_get(item)
        data && data.respond_to?(:is_machine?) && data.is_machine? ? data.move : nil
      end
      move = ->(m) { defined?(GameData::Move) ? GameData::Move.try_get(m) || m : m }
      { 'tms' => tms.compact.uniq.map { |m| named(move.(m)) }.compact }
    end

    # The items the player has: the bag's pockets and the PC's item storage, each as [name, how many].
    def items
      bag = $PokemonBag
      pc = $PokemonGlobal.respond_to?(:pcItemStorage) ? $PokemonGlobal.pcItemStorage : nil
      [['Bag', bag.respond_to?(:pockets) && bag.pockets ? item_list(bag.pockets.compact.flatten(1)) : []],
       ['PC', pc.respond_to?(:items) && pc.items ? item_list(pc.items) : []]]
    end

    def item_list(pairs)
      pairs.select { |e| e.is_a?(Array) && e[0] && e[1].to_i > 0 }.map { |item, n| [item_name(item), n.to_i] }
    end

    def item_name(item)
      data = defined?(GameData::Item) ? GameData::Item.try_get(item) : nil
      data ? data.name.to_s : item.to_s
    end

    # The name of one of the game's things (a nature, ability, item or move: game data with a name), else its id.
    def named(thing)
      return nil if thing.nil?
      thing.respond_to?(:name) ? thing.name.to_s : thing.to_s
    end

    def save_count
      $game_system && $game_system.respond_to?(:save_count) ? $game_system.save_count : 0
    end

    def map_name
      return nil if $game_map.nil?
      $game_map.respond_to?(:name) ? $game_map.name.to_s : $game_map.map_id.to_s
    end

    def online_battle?(battle)
      defined?(PokeBattle_CableClub) && battle.is_a?(PokeBattle_CableClub)
    end

    def trainer_battle?(battle)
      battle.respond_to?(:opponent) && !battle.opponent.nil?
    end

    # Its big fights are its gyms, Elite Four and Champion: nothing else to report.
    def big_fight?(_vs)
      false
    end

    # Who a battle is against: the trainers' names, or the wild Pokemon's species.
    def opponent_of(battle)
      foe = battle.respond_to?(:opponent) ? battle.opponent : nil
      return Array(foe).compact.map { |t| t.respond_to?(:full_name) ? t.full_name : t.name }.join(' & ') if foe
      wild = (battle.respond_to?(:party2) ? battle.party2 : []).compact.first
      wild ? "wild #{wild.species}" : 'wild'
    end

    # The game's scripts (Data/Scripts.rxdata and the compiled plugins) as one digest, and each plugin folder as one:
    # a mod is a plugin folder, so a new or changed folder shows. The connector's own folder isn't listed, nor its
    # entry in the compiled plugins (every connector version rewrites it): the post carries its version.
    def game_files
      game = [['Data/Scripts.rxdata', DraftWatch.file_digest('Data/Scripts.rxdata')],
              [COMPILED, compiled_digest]].select { |f, _| File.file?(f) }.map { |f, d| "#{f}=#{d}" }.join("\n")
      mods = Dir.glob('Plugins/*/').sort.reject { |d| d == 'Plugins/Draft Connector/' }.map do |dir|
        files = Dir.glob("#{dir}**/*").sort.select { |f| File.file?(f) }
        listing = files.map { |f| "#{f}=#{DraftWatch.file_digest(f)}" }.join("\n")
        [dir.chomp('/'), format('%08x', DraftWatch.crc(listing))]
      end
      { 'game' => format('%08x', DraftWatch.crc(game)), 'mods' => mods }
    end

    # The compiled plugins' digest without the connector's own entry, so players on the same game and mods match
    # whichever connector version they run. A file that isn't the game's compiled plugins is taken whole.
    def compiled_digest
      return nil unless File.file?(COMPILED)
      plugins = File.open(COMPILED, 'rb') { |f| Marshal.load(f) }
      return DraftWatch.file_digest(COMPILED) unless plugins.is_a?(Array)
      data = Marshal.dump(plugins.reject { |p| p.is_a?(Array) && p[0] == PLUGIN })
      format('%08x-%x', DraftWatch.crc(data), data.bytesize)
    rescue StandardError, TypeError, ArgumentError
      DraftWatch.file_digest(COMPILED)
    end
  end
end

# The game's top-level methods (private methods of Object): the debug menu and trades with in-game characters.
DraftHook.around('Object', :pbDebugMenu, :watch) do |game, *args|
  DraftWatch.debug_menu { game.call(*args) }
end

DraftHook.around('Object', :pbStartTrade, :watch) do |game, pokemonIndex, newpoke, nickname, trainerName, *rest, **kw|
  DraftWatch.trade(pokemonIndex, trainerName, false) do
    game.call(pokemonIndex, newpoke, nickname, trainerName, *rest, **kw)
  end
end

# The debug screen for one Pokemon (the party's, the PC's and the battle setup's all share it).
DraftHook.around('PokemonDebugMixin', :pbPokemonDebug, :watch) do |game, pkmn, *rest|
  DraftWatch.pokemon_debug(pkmn) { game.call(pkmn, *rest) }
end

# Saving and loading (Essentials' Game module).
DraftHook.around('Game', :save, :watch, singleton: true) do |game, *args, **kw|
  DraftWatch.saving
  game.call(*args, **kw)
end

DraftHook.around('Game', :load, :watch, singleton: true) do |game, *args, **kw|
  result = game.call(*args, **kw)
  DraftWatch.loaded
  result
end

# A Cable Club trade with another player's game.
DraftHook.around('CableClub', :do_trade, :watch, singleton: true) do |game, index, you, your_pkmn|
  DraftWatch.guard { your_pkmn.instance_variable_set(:@draft_from, ['online', you.name.to_s]) }
  DraftWatch.trade(index, you.name, true) { game.call(index, you, your_pkmn) }
end

DraftWatch.hook(pokemon: 'Pokemon', commands: 'CommandMenuList')

# A Cable Club battle with another player's game (Chasm Cable Club's PokeBattle_CableClub, played out by the base
# pbStartBattle, which it doesn't replace).
DraftHook.around('PokeBattle_Battle', :pbStartBattle, :link) do |game, *args|
  DraftGame.online_battle?(self) ? DraftWatch.linked(self) { game.call(*args) } : game.call(*args)
end
