# Pokemon Rejuvenation (v13.5): what differs from the rest of the Rebornverse engine (games/rebornverse/game.rb).
# Every name here is the game's own (Scripts/CharacterSwitch.rb, TrainerCard.rb, Rejuv/SystemConstants.rb).
module DraftGame
  class << self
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

    # Whether the relearner teaches egg moves now: once the player holds HM02 (Scripts/MoveRelearner.rb,
    # pbGetRelearnableMoves).
    def egg_moves?
      bag = $PokemonBag
      !!(bag.respond_to?(:pbHasItem?) && bag.pbHasItem?(:HM02))
    end

    # Which of the game's badge pictures the card draws: the second set from story point 11 on.
    def badge_art
      $game_variables && $game_variables[:V13Story].to_i >= 11 ? 1 : 0
    end
  end
end
