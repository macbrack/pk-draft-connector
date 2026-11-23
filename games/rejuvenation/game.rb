# Pokemon Rejuvenation (v13.5, Reborn's Essentials fork on mkxp-z, Ruby 3.1): what the connector reads from the game.
# Every name here is the base game's own (Scripts/Pokemon.rb, Trainer.rb, TrainerCard.rb, CharacterSwitch.rb).
module DraftGame
  class << self
    def ready?
      !$Trainer.nil? && !$PokemonStorage.nil?
    end

    # Rejuvenation's character switch has the player play as someone else, with that character's team; its
    # NotPlayerCharacter switch is on meanwhile. Nothing is sent, blocked or marked then.
    def other_character?
      !!($game_switches && $game_switches[:NotPlayerCharacter])
    end

    # The player's trainer ID, the playthrough's identity; while they play as another character, their own (the
    # character switch keeps it in PlayerDataBackup).
    def player_id
      return nil if $Trainer.nil? || !$Trainer.respond_to?(:id)
      return $Trainer.id unless other_character?
      backup = $game_variables ? $game_variables[:PlayerDataBackup] : nil
      backup.is_a?(Array) ? backup[3] : nil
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

    def boxed
      $PokemonStorage.boxes.flat_map { |box| box.pokemon.compact }
    end

    def egg?(pkmn)
      pkmn.isEgg?
    end

    # [dex number, species, form, level]: the dex number is the species id the bot's roster uses.
    def entry(pkmn)
      [pkmn.dexnum, pkmn.species.to_s, pkmn.form.to_i, pkmn.level]
    end

    def badges
      got = $Trainer.respond_to?(:badges) ? $Trainer.badges : nil
      got ? got.each_index.select { |i| got[i] } : []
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

    # Which of the game's badge pictures the card draws: the second set from story point 11 on.
    def badge_art
      $game_variables && $game_variables[:V13Story].to_i >= 11 ? 1 : 0
    end

    # Seconds played, as the trainer card counts them.
    def play_time
      return nil unless defined?(Graphics) && Graphics.respond_to?(:time_passed) && Graphics.respond_to?(:start_playing)
      Graphics.time_passed / 40 + (Process.clock_gettime(Process::CLOCK_MONOTONIC) - Graphics.start_playing).to_i
    end
  end
end
