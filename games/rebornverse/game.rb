# The Rebornverse engine (Reborn's Essentials fork on mkxp-z, Ruby 3.1, shared by Pokemon Reborn and Rejuvenation):
# what the connector reads from the game. Every name here is the engine's own (Scripts/Pokemon.rb,
# Battle_Trainer.rb, Storage.rb, TrainerCard.rb, Utilities.rb), the same in both games. Each game's own game.rb adds
# what differs: whether the player is playing as someone else (other_character?), their trainer ID meanwhile
# (player_id) and which badge pictures the card draws (badge_art).
module DraftGame
  class << self
    def ready?
      !$Trainer.nil? && !$PokemonStorage.nil?
    end

    def trainer_name
      $Trainer.name
    end

    def badge_count
      $Trainer.numbadges
    end

    def party
      $Trainer.party.compact
    end

    # The PC boxes as [index, name, size, [[slot, Pokemon]...]] (spec section 2's `pc`), for the box on a stream.
    def storage
      DraftTracker.box_list($PokemonStorage.boxes.each_with_index)
    end

    def boxed
      storage.flat_map { |box| box[3].map(&:last) }
    end

    def egg?(pkmn)
      pkmn.isEgg?
    end

    # Whether it's shiny; nil when the Pokemon can't say.
    def shiny?(pkmn)
      pkmn.respond_to?(:isShiny?) ? pkmn.isShiny? == true : nil
    end

    # [dex number, species, form, level]: the dex number is the species id the bot's roster uses.
    def entry(pkmn)
      [pkmn.dexnum, pkmn.species.to_s, pkmn.form.to_i, pkmn.level]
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

    # The file the trainer card draws the player with, nil when the engine has none.
    def sprite_file
      return nil unless respond_to?(:pbPlayerSpriteFile, true) && $Trainer.respond_to?(:trainertype)
      file = pbPlayerSpriteFile($Trainer.trainertype)
      file && respond_to?(:pbResolveBitmap, true) ? pbResolveBitmap(file) : nil
    end

    # The rest of the trainer card (Scripts/TrainerCard.rb), read when posting.
    def card
      t = $Trainer
      dex = t.respond_to?(:pokedex) ? t.pokedex : nil
      out = { 'badge_art' => badge_art }
      out['id'] = t.publicID(t.id).to_i if t.respond_to?(:publicID)
      out['money'] = t.money.to_i if t.respond_to?(:money)
      out['owned'] = dex.getOwnedCount.to_i if dex.respond_to?(:getOwnedCount)
      out['seen'] = dex.getSeenCount.to_i if dex.respond_to?(:getSeenCount)
      out['time'] = play_time
      out
    end

    # A tournament prize's item (core/gifts.rb) by the key the bot gives (LIFEORB): the engine keys items by that
    # symbol in $cache.items (Scripts/Items.rb); nil when the game has no such item.
    def item_for(key)
      items = defined?($cache) && $cache.respond_to?(:items) ? $cache.items : nil
      sym = key.to_sym
      items.respond_to?(:key?) && items.key?(sym) ? sym : nil
    end

    def item_name(item)
      respond_to?(:getItemName, true) ? getItemName(item).to_s : item.to_s
    end

    # Into the bag (Scripts/Bag.rb, PokemonBag#pbStoreItem: false when that slot is full).
    def give_item(item)
      $PokemonBag.respond_to?(:pbStoreItem) && $PokemonBag.pbStoreItem(item, 1) ? true : false
    end

    # Seconds played, as the trainer card counts them.
    def play_time
      return nil unless defined?(Graphics) && Graphics.respond_to?(:time_passed) && Graphics.respond_to?(:start_playing)
      Graphics.time_passed / 40 + (Process.clock_gettime(Process::CLOCK_MONOTONIC) - Graphics.start_playing).to_i
    end
  end
end

# The player saving claims a waiting link for the playthrough they saved (DraftTracker.saved). Every save goes
# through the base game's top-level pbSave (Save.rb: the save screen, the quick save, the emergency save), which
# answers whether it saved.
DraftHook.around('Object', :pbSave, :tracker) do |game, *args|
  saved = game.call(*args)
  DraftTracker.saved if saved
  saved
end
