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
      file = 'Data/PluginScripts.rxdata'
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

    # Who a battle is against: the trainers' names, or the wild Pokemon's species.
    def opponent_of(battle)
      foe = battle.respond_to?(:opponent) ? battle.opponent : nil
      return Array(foe).compact.map { |t| t.respond_to?(:full_name) ? t.full_name : t.name }.join(' & ') if foe
      wild = (battle.respond_to?(:party2) ? battle.party2 : []).compact.first
      wild ? "wild #{wild.species}" : 'wild'
    end

    # The game's scripts (Data/Scripts.rxdata and the compiled plugins) as one digest, and each plugin folder as one:
    # a mod is a plugin folder, so a new or changed folder shows. The connector's own folder isn't listed: the post
    # carries its version.
    def game_files
      game = %w[Data/Scripts.rxdata Data/PluginScripts.rxdata].select { |f| File.file?(f) }
                                                              .map { |f| "#{f}=#{DraftWatch.file_digest(f)}" }.join("\n")
      mods = Dir.glob('Plugins/*/').sort.reject { |d| d == 'Plugins/Draft Connector/' }.map do |dir|
        files = Dir.glob("#{dir}**/*").sort.select { |f| File.file?(f) }
        listing = files.map { |f| "#{f}=#{DraftWatch.file_digest(f)}" }.join("\n")
        [dir.chomp('/'), format('%08x', defined?(Zlib) ? Zlib.crc32(listing) : listing.sum(32))]
      end
      { 'game' => format('%08x', defined?(Zlib) ? Zlib.crc32(game) : game.sum(32)), 'mods' => mods }
    end
  end
end

module DraftWatch
  # The game's top-level methods (private methods of Object): the debug menu and trades with in-game characters.
  module EngineHook
    private

    def pbDebugMenu(*args)
      DraftWatch.debug_menu { super }
    end

    def pbStartTrade(pokemonIndex, newpoke, nickname, trainerName, *rest, **kw)
      DraftWatch.trade(pokemonIndex, trainerName, false) { super }
    end
  end

  # The debug screen for one Pokemon (the party's, the PC's and the battle setup's all share it).
  module PokemonDebugHook
    def pbPokemonDebug(pkmn, *rest)
      DraftWatch.pokemon_debug(pkmn) { super }
    end
  end

  # Saving and loading (Essentials' Game module).
  module SaveHook
    def save(*args, **kw)
      DraftWatch.saving
      super
    end

    def load(*args, **kw)
      result = super
      DraftWatch.loaded
      result
    end
  end

  # A Cable Club trade with another player's game.
  module CableTradeHook
    def do_trade(index, you, your_pkmn)
      DraftWatch.guard { your_pkmn.instance_variable_set(:@draft_from, ['online', you.name.to_s]) }
      DraftWatch.trade(index, you.name, true) { super }
    end
  end
end

class Pokemon
  prepend DraftWatch::PokemonHook
end

class CommandMenuList
  prepend DraftWatch::CommandHook
end

class PokeBattle_Battle
  prepend DraftWatch::BattleHook
end

module PokemonDebugMixin
  prepend DraftWatch::PokemonDebugHook
end

Object.prepend(DraftWatch::EngineHook)
Game.singleton_class.prepend(DraftWatch::SaveHook) if defined?(Game)
CableClub.singleton_class.prepend(DraftWatch::CableTradeHook) if defined?(CableClub)
