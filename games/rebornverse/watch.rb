# Fair play in the Rebornverse engine (Reborn and Rejuvenation): what DraftWatch (core/watch.rb) reads from the game,
# and where it hooks in. Every name here is the engine's own, the same in both games (Scripts/Pokemon.rb, Debug.rb,
# Save.rb, Load.rb, Trading.rb, Battle.rb, Game_System.rb); each game's own watch.rb adds its difficulty and codes
# (fair_settings) and, in Reborn, its online trades.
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

    # Who a battle is against: the trainers' names, or the wild Pokemon's species.
    def opponent_of(battle)
      foe = battle.instance_variable_get(:@opponent)
      if foe
        names = Array(foe).compact.map { |t| t.respond_to?(:fullname) ? t.fullname : t.name }
        return names.join(' & ')
      end
      wild = (battle.instance_variable_get(:@party2) || []).compact.first
      wild ? "wild #{wild.species}" : 'wild'
    end

    # The game's scripts as one digest (Scripts/ and the loader in Data/Scripts.rxdata), and each file the patch folder
    # adds that changes the game: its mods (patch/Mods) and data (patch/Data). Graphics, audio and fonts change only
    # the look. The connector's own file isn't listed: the post carries its version.
    def game_files
      scripts = (Dir.glob('Scripts/**/*.rb').sort + ['Data/Scripts.rxdata']).select { |f| File.file?(f) }
      game = scripts.map { |f| "#{f}=#{DraftWatch.file_digest(f)}" }.join("\n")
      mods = Dir.glob('patch/{Mods,Data}/**/*').sort.select { |f| File.file?(f) && f != DRAFT_SCRIPT }
      { 'game' => format('%08x', defined?(Zlib) ? Zlib.crc32(game) : game.sum(32)),
        'mods' => mods.map { |f| [f, DraftWatch.file_digest(f)] } }
    end
  end
end

module DraftWatch
  # The engine's top-level methods (private methods of Object): the debug menu, the debug screen for a Pokemon,
  # saving and loading, and trades with in-game characters.
  module EngineHook
    private

    def pbDebugMenu(*args)
      DraftWatch.debug_menu { super }
    end

    def pbPokemonDebug(origin, pkmn, *rest)
      DraftWatch.pokemon_debug(pkmn) { super }
    end

    def saveNew(*args)
      DraftWatch.saving
      super
    end

    def checkConversions(*args)
      DraftWatch.loaded
      super
    end

    def pbStartTrade(pokemonIndex, newpoke, nickname, trainerName, *rest, **kw)
      partner = DraftGame.online_partner(rest)
      DraftWatch.trade(pokemonIndex, partner || trainerName, !partner.nil?) { super }
    end
  end
end

class PokeBattle_Pokemon
  prepend DraftWatch::PokemonHook
end

class CommandList
  prepend DraftWatch::CommandHook
end

class PokeBattle_Battle
  prepend DraftWatch::BattleHook
end

Object.prepend(DraftWatch::EngineHook)
