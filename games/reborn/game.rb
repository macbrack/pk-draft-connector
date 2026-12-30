# Pokemon Reborn (Episode 19.5, with or without the AllGen mod): what differs from the rest of the Rebornverse engine
# (games/rebornverse/game.rb). Every name here is the game's own (Scripts/Utilities.rb, Battle_Trainer.rb).
module DraftGame
  class << self
    # Where the story has the player play as someone else, it shows that character's name, money and badges through
    # loadTrainerCard, which keeps the player's own in tempname, tempmoney, tempbadges and tempid until
    # restoreTrainerCard puts them back. The temp fields stay set after that, so "playing as someone else" is: the
    # card holds badges other than the player's own (restoreTrainerCard puts back that very array) under a name other
    # than theirs. Both must hold, so a later change to either can't leave the player stuck as someone else and
    # their sync switched off. Nothing is sent, blocked or marked meanwhile.
    def other_character?
      t = $Trainer
      return false if t.nil? || !t.respond_to?(:tempbadges) || t.tempbadges.nil?
      !t.badges.equal?(t.tempbadges) && t.name != t.tempname
    end

    # The player's trainer ID, the playthrough's identity; while they play as someone else, their own (tempid, as
    # loadTrainerCard may show the other character's).
    def player_id
      return nil if $Trainer.nil? || !$Trainer.respond_to?(:id)
      other_character? ? $Trainer.tempid : $Trainer.id
    end

    # Whether the relearner teaches egg moves now: AllGen's `eggmoves` code turns on switch 3085
    # (patch/Mods/RebornScripts.rb), which its relearner checks (MoveTutor.rb, pbRelearnMoveTutorEggMoves).
    def egg_moves?
      !!($game_switches && $game_switches[3085])
    end

    # Reborn's trainer card has one set of badge pictures (Graphics/Pictures/badges).
    def badge_art
      0
    end
  end
end
