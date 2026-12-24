# Fair play in the Rebornverse engine (Reborn and Rejuvenation): what DraftWatch (core/watch.rb) reads from the game,
# and where it hooks in. Every name here is the engine's own, the same in both games (Scripts/Pokemon.rb, Debug.rb,
# Save.rb, Load.rb, Trading.rb, Battle.rb, Game_System.rb, HiddenMoves.rb); each game's own watch.rb adds its
# difficulty and codes (fair_settings) and, in Reborn, its online trades.
module DraftGame
  DRAFT_SCRIPT = 'patch/Mods/zzzz_draft_connector.rb'   # the connector itself (tools/build.rb), never a mod to flag

  class << self
    # The other player of an online trade made through pbStartTrade (its extra arguments), or nil for a trade with
    # one of the game's characters. Reborn's online trades go through Scene_Trade instead (games/reborn/watch.rb).
    def online_partner(_rest)
      nil
    end

    def debug?
      !!$DEBUG
    end

    # Only Tectonic's install starts the game in debug mode on purpose.
    def setup_run?
      false
    end

    def connector_version
      defined?(DRAFT_CONNECTOR_VERSION) ? DRAFT_CONNECTOR_VERSION : nil
    end

    # Every Pokemon the player holds: the party, the boxes and the day care, eggs included.
    def held
      return [] unless ready?
      care = $PokemonGlobal.respond_to?(:daycare) && $PokemonGlobal.daycare.is_a?(Array) ? $PokemonGlobal.daycare : []
      $Trainer.party.compact + $PokemonStorage.boxes.flat_map { |box| box.pokemon.compact } +
        care.map { |slot| slot.is_a?(Array) ? slot[0] : nil }.compact
    end

    # The game's version (Reborn's GAMEVERSION, Rejuvenation's GAME_VERSION), which a save is converted to on load.
    def game_version
      defined?(GAME_VERSION) ? GAME_VERSION : defined?(GAMEVERSION) ? GAMEVERSION : nil
    end

    def mon_id(pkmn)
      pkmn.respond_to?(:personalID) ? pkmn.personalID : nil
    end

    # What only play should change about a Pokemon between a save and its load.
    def mon_digest(pkmn)
      moves = pkmn.respond_to?(:moves) && pkmn.moves ? pkmn.moves.compact.map { |m| m.respond_to?(:move) ? m.move : m.to_s } : []
      [pkmn.personalID, pkmn.species, pkmn.form, pkmn.exp, pkmn.iv, pkmn.ev, moves, pkmn.item, pkmn.trainerID]
    end

    def money
      $Trainer.respond_to?(:money) ? $Trainer.money : 0
    end

    # ---- the baseline (DraftWatch.baseline) ----

    # Where the player's Pokemon are kept, each place with its Pokemon: the party, each box that holds any (by the
    # name the player gave it), the day care.
    def places
      return [] unless ready?
      out = [['Party', $Trainer.party.compact]]
      $PokemonStorage.boxes.each_with_index do |box, i|
        mons = box.pokemon.compact
        out << [box.respond_to?(:name) && !box.name.to_s.empty? ? box.name.to_s : "Box #{i + 1}", mons] unless mons.empty?
      end
      care = $PokemonGlobal.respond_to?(:daycare) && $PokemonGlobal.daycare.is_a?(Array) ? $PokemonGlobal.daycare : []
      cared = care.map { |slot| slot.is_a?(Array) ? slot[0] : nil }.compact
      out << ['Day care', cared] unless cared.empty?
      out
    end

    # One Pokemon in detail (Scripts/Pokemon.rb): its nickname, nature, ability, held item, moves, IVs, EVs and stats,
    # and who it is: its personal ID and its original trainer's name and 32-bit ID (`pid`, `ot`, `tid`), which no
    # trade or evolution changes. IVs and EVs are kept in the order the bot reads them: HP, Atk, Def, SpA, SpD, Spe
    # (calcStats). Who it is is read as the save keeps it: Rejuvenation's personalID method can return a hidden one.
    def mon_detail(pkmn)
      six = ->(v) { v.is_a?(Array) && v.length >= 6 ? v.first(6).map(&:to_i) : nil }
      moves = pkmn.respond_to?(:moves) && pkmn.moves ? pkmn.moves.compact.map { |m| m.respond_to?(:move) ? m.move : m } : []
      { 'n' => pkmn.respond_to?(:name) ? pkmn.name.to_s : nil,
        'nature' => pkmn.respond_to?(:nature) ? pkmn.nature.to_s : nil,
        'ability' => pkmn.respond_to?(:ability) && pkmn.ability ? named(:getAbilityName, pkmn.ability) : nil,
        'item' => pkmn.respond_to?(:item) && pkmn.item ? named(:getItemName, pkmn.item) : nil,
        'moves' => moves.reject { |m| m.nil? || m == 0 }.map { |m| named(:getMoveName, m) },
        'iv' => pkmn.respond_to?(:iv) ? six.(pkmn.iv) : nil, 'ev' => pkmn.respond_to?(:ev) ? six.(pkmn.ev) : nil,
        'stats' => %i[totalhp attack defense spatk spdef speed].map { |m| pkmn.respond_to?(m) ? pkmn.send(m).to_i : 0 },
        'shiny' => shiny?(pkmn), 'egg' => egg?(pkmn) }
        .merge(identity(pkmn))
    end

    def identity(pkmn)
      pid, ot, tid = %i[@personalID @ot @trainerID].map { |v| pkmn.instance_variable_get(v) }
      { 'pid' => pid.is_a?(Integer) ? pid : nil, 'ot' => ot.nil? ? nil : ot.to_s[0, 40],
        'tid' => tid.is_a?(Integer) ? tid : nil }
    end

    # The items the player has: the bag's pockets and the PC's item storage, each as [name, how many].
    def items
      bag = $PokemonBag
      pc = $PokemonGlobal.respond_to?(:pcItemStorage) ? $PokemonGlobal.pcItemStorage : nil
      [['Bag', bag.respond_to?(:pockets) && bag.pockets ? item_list(bag.pockets.compact.flatten(1), bag) : []],
       ['PC', pc.respond_to?(:items) && pc.items ? item_list(pc.items, pc) : []]]
    end

    # A pocket lists each item once and the bag counts it (pbQuantity, Party.rb); a list of [item, count] pairs (an
    # older store) counts itself.
    def item_list(entries, holder)
      entries.map { |e| e.is_a?(Array) ? [e[0], e[1].to_i] : [e, holder.respond_to?(:pbQuantity) ? holder.pbQuantity(e).to_i : 1] }
             .select { |item, n| item && n > 0 }.uniq(&:first).map { |item, n| [named(:getItemName, item), n] }
    end

    # A name as the game shows it, through the engine's own lookup when it has it (else the item's or move's id).
    def named(lookup, id)
      respond_to?(lookup, true) ? send(lookup, id).to_s : id.to_s
    end

    # Whether the game's own rules let the player use a field move now, debug mode aside (HiddenMoves.rb): a party
    # Pokemon that knows it, or one a code lends it (pbCheckMove; Reborn's and Rejuvenation's easyhms), or its golden
    # item with the move's TM or HM (Reborn checks those beside pbCheckMove, Rejuvenation inside it). Rejuvenation's
    # pbCheckMove answers :Debug for debug mode with Ctrl held, which is no Pokemon at all.
    def field_allowed?(move)
      return true unless respond_to?(:pbCheckMove, true)
      finder = send(:pbCheckMove, move)
      return true if finder && finder != :Debug
      gold = defined?(PBStuff) && PBStuff.const_defined?(:HMTOGOLDITEM) ? PBStuff::HMTOGOLDITEM[move] : nil
      bag = $PokemonBag
      return false unless gold && bag.respond_to?(:pbHasItem?) && bag.pbHasItem?(gold)
      tm = respond_to?(:getTMFromMove, true) ? send(:getTMFromMove, move) : nil
      tm.nil? || bag.pbHasItem?(tm.respond_to?(:item) ? tm.item : tm)
    end

    def save_count
      $game_system && $game_system.respond_to?(:save_count) ? $game_system.save_count : 0
    end

    def map_name
      return nil if $game_map.nil?
      id = $game_map.map_id
      respond_to?(:pbGetMapNameFromId, true) ? pbGetMapNameFromId(id).to_s : id.to_s
    end

    def online_battle?(battle)
      battle.respond_to?(:isOnline?) && battle.isOnline?
    end

    def trainer_battle?(battle)
      !battle.instance_variable_get(:@opponent).nil?
    end

    # Who a battle is against: the trainers' names, or the wild Pokemon's species. Rejuvenation keeps each side as a
    # list of parties (@party2[0] is the foe's), Reborn as one party.
    def opponent_of(battle)
      foe = battle.instance_variable_get(:@opponent)
      if foe
        names = Array(foe).compact.map { |t| t.respond_to?(:fullname) ? t.fullname : t.name }
        return names.join(' & ')
      end
      wild = Array(battle.instance_variable_get(:@party2)).flatten.compact.first
      wild ? "wild #{wild.species}" : 'wild'
    end

    # The game's scripts as one digest (Scripts/ and the loader in Data/Scripts.rxdata), and each file the patch folder
    # adds that changes the game: its mods (patch/Mods) and data (patch/Data). Graphics, audio and fonts change only
    # the look. The connector's own file isn't listed: the post carries its version.
    def game_files
      scripts = (Dir.glob('Scripts/**/*.rb').sort + ['Data/Scripts.rxdata']).select { |f| File.file?(f) }
      game = scripts.map { |f| "#{f}=#{DraftWatch.file_digest(f)}" }.join("\n")
      mods = Dir.glob('patch/{Mods,Data}/**/*').sort.select { |f| File.file?(f) && f != DRAFT_SCRIPT }
      { 'game' => format('%08x', DraftWatch.crc(game)),
        'mods' => mods.map { |f| [f, DraftWatch.file_digest(f)] } }
    end
  end
end

# The engine's top-level methods (private methods of Object): the debug menu, the debug screen for a Pokemon,
# saving and loading, and trades with in-game characters.
DraftHook.around('Object', :pbDebugMenu, :watch) do |game, *args|
  DraftWatch.debug_menu { game.call(*args) }
end

DraftHook.around('Object', :pbPokemonDebug, :watch) do |game, origin, pkmn, *rest|
  DraftWatch.pokemon_debug(pkmn) { game.call(origin, pkmn, *rest) }
end

DraftHook.around('Object', :saveNew, :watch) do |game, *args|
  DraftWatch.saving
  game.call(*args)
end

DraftHook.around('Object', :checkConversions, :watch) do |game, *args|
  DraftWatch.loaded
  game.call(*args)
end

DraftHook.around('Object', :pbStartTrade, :watch) do |game, pokemonIndex, newpoke, nickname, trainerName, *rest, **kw|
  partner = DraftGame.online_partner(rest)
  DraftWatch.trade(pokemonIndex, partner || trainerName, !partner.nil?) do
    game.call(pokemonIndex, newpoke, nickname, trainerName, *rest, **kw)
  end
end

# The field moves the overworld asks for (HiddenMoves.rb, Kernel's own methods): each answers whether the move was
# used, and debug mode lets each through with no Pokemon that knows it. Strength answers yes again while it's in
# force (Rejuvenation), which isn't a use.
{ pbCut: :CUT, pbRockSmash: :ROCKSMASH, pbStrength: :STRENGTH, pbSurf: :SURF, pbLavaSurf: :MAGMADRIFT,
  pbWaterfallDialogue: :WATERFALL, pbDive: :DIVE, pbSurfacing: :DIVE, pbRockClimb: :ROCKCLIMB }.each do |name, move|
  DraftHook.around('Kernel', name, :watch, singleton: true) do |game, *args|
    active = move == :STRENGTH && $PokemonMap.respond_to?(:strengthUsed) && $PokemonMap.strengthUsed
    map = DraftGame.map_name   # where it was used: Dive and Surfacing move the player to another map
    used = game.call(*args)
    DraftWatch.field_move(move, used, active, map)
    used
  end
end

# The same moves from the party screen and Rejuvenation's Smart Travel (Fly, Flash, Dig, Teleport): the user is the
# Pokemon that knows the move, or :Debug where Rejuvenation's debug mode stood in for one.
DraftHook.around('Kernel', :pbUseHiddenMove, :watch, singleton: true) do |game, pokemon, move|
  used = game.call(pokemon, move)
  DraftWatch.field_move(move, used) if pokemon == :Debug
  used
end

DraftWatch.hook(pokemon: 'PokeBattle_Pokemon', commands: 'CommandList')
