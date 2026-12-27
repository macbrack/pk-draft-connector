# Pokemon Tectonic (Essentials v19.1 on mkxp-z, Ruby 3.1): what the connector reads from the game. Every name here is
# the game's own (the Chasm plugins in Data/PluginScripts.rxdata: Trainer.rb, Player.rb, PokemonStorage.rb,
# TrainerCard.rb).
#
# Tectonic numbers its Pokemon its own way: pokemon.txt's order, with regional forms as species of their own
# (A. Rattata is ARATTATA). The connector sends those numbers, keys and form numbers as they are; the bot reads them
# through its table of the game's numbers and writes the roster in them (poke-drafter docs/game-sync-spec.md,
# "Species and form numbers").
module DraftGame
  PLUGIN = 'Draft Connector'               # the connector's plugin: its Plugins/ folder and its compiled entry
  PLUGIN_DIR = "Plugins/#{PLUGIN}/"
  COMPILED = 'Data/PluginScripts.rxdata'   # the plugins as the game runs them, compiled by a Debug start

  class << self
    def ready?
      !$Trainer.nil? && !$PokemonStorage.nil?
    end

    # Tectonic has no character switch: the player is always themselves.
    def other_character?
      false
    end

    def player_id
      $Trainer && $Trainer.respond_to?(:id) ? $Trainer.id : nil
    end

    def trainer_name
      $Trainer.name
    end

    def badge_count
      $Trainer.badge_count
    end

    def party
      $Trainer.party.compact
    end

    # Every box but the donation boxes, where the player puts Pokemon they give away, as [index, name, size,
    # [[slot, Pokemon]...]] (spec section 2's `pc`); a box keeps its index in the game's PC.
    def storage
      DraftTracker.box_list($PokemonStorage.boxes.each_with_index
                                         .reject { |box, _| box.respond_to?(:isDonationBox?) && box.isDonationBox? })
    end

    def boxed
      storage.flat_map { |box| box[3].map(&:last) }
    end

    def egg?(pkmn)
      pkmn.egg?
    end

    # Whether it's shiny; nil when the Pokemon can't say.
    def shiny?(pkmn)
      pkmn.respond_to?(:shiny?) ? pkmn.shiny? == true : nil
    end

    # [the game's number for the species, its key, its form, level]. The number is the base species' id_number: a
    # form has one of its own, numbered after every species, which the roster never uses.
    def entry(pkmn)
      [species_number(pkmn.species), pkmn.species.to_s, pkmn.form.to_i, pkmn.level]
    end

    # The roster's bit for a species (a symbol such as :RATTATA), nil for one the game doesn't have.
    def species_number(species)
      data = GameData::Species.try_get(species)
      data ? data.id_number : nil
    end

    def badges
      got = $Trainer.respond_to?(:badges) ? $Trainer.badges : nil
      got ? got.each_index.select { |i| got[i] } : []
    end

    # Whether the player has beaten the Champion: the Hall of Fame entry the win makes (Scripts/HallOfFame.rb counts
    # them in hallOfFameLastNumber, which only grows).
    def champion?
      global = $PokemonGlobal
      global.respond_to?(:hallOfFameLastNumber) && global.hallOfFameLastNumber.to_i > 0
    end

    # The file the trainer card draws the player with, nil when there's none.
    def sprite_file
      return nil unless defined?(GameData::TrainerType) && $Trainer.respond_to?(:trainer_type)
      file = GameData::TrainerType.player_front_sprite_filename($Trainer.trainer_type)
      file && respond_to?(:pbResolveBitmap, true) ? pbResolveBitmap(file) : nil
    end

    # The rest of the trainer card (TrainerCard.rb), read when posting. Tectonic has one set of badge pictures.
    def card
      t = $Trainer
      dex = t.respond_to?(:pokedex) ? t.pokedex : nil
      out = {}
      out['id'] = t.public_ID.to_i if t.respond_to?(:public_ID)
      out['money'] = t.money.to_i if t.respond_to?(:money)
      out['owned'] = dex.owned_count.to_i if dex.respond_to?(:owned_count)
      out['seen'] = dex.seen_count.to_i if dex.respond_to?(:seen_count)
      out['time'] = play_time
      out
    end

    # A tournament prize's item (core/gifts.rb) by the key the bot gives (LIFEORB): GameData::Item's id; nil when
    # the game has no such item.
    def item_for(key)
      sym = key.to_sym
      defined?(GameData::Item) && GameData::Item.exists?(sym) ? sym : nil
    end

    def item_name(item)
      GameData::Item.get(item).name.to_s
    end

    # Into the bag (Chasm Other/Items/ItemBag.rb: all or nothing, false when it has no room).
    def give_item(item)
      $PokemonBag.respond_to?(:pbStoreAllOrNone) && $PokemonBag.pbStoreAllOrNone(item, 1) ? true : false
    end

    # Seconds played, as the trainer card counts them.
    def play_time
      return nil unless defined?(Graphics) && Graphics.respond_to?(:frame_count) && Graphics.respond_to?(:frame_rate)
      Graphics.frame_count / Graphics.frame_rate
    end
  end
end

# The player saving claims a waiting link for the playthrough they saved (DraftTracker.saved). Every save goes
# through Game.save (the save screen, the auto save, Battle Frontier challenges), which answers whether it saved.
DraftHook.around('Game', :save, :tracker, singleton: true) do |game, *args, **opts|
  saved = game.call(*args, **opts)
  DraftTracker.saved if saved
  saved
end
