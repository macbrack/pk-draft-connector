# Fair play in Pokemon Rejuvenation: its difficulty, its codes and its free switches (the rest is the engine's,
# games/rebornverse/watch.rb).
#
# The difficulty is chosen at the start and kept in the DifficultyModes variable (Rejuv/Battle/Difficulty Modes.rb:
# 1 Casual, 2 Intense, anything else Normal). The codes (passwords, Scripts/Passwords.rb) are the game's own list of
# those on, pbActivePasswords, each with its name and aliases; a pack's codes are each on by themselves, and the
# packs are sent apart.
module DraftGame
  DIFFICULTIES = { 1 => 'Casual', 2 => 'Intense' }.freeze

  class << self
    def fair_settings
      mode = $game_variables ? $game_variables[:DifficultyModes].to_i : 0
      codes = respond_to?(:pbActivePasswords, true) ? pbActivePasswords : []
      { 'difficulty' => DIFFICULTIES.fetch(mode, 'Normal'),
        'codes' => codes.map { |pw| code_names(pw) }.reject(&:empty?) }
    end

    # Its packs (Rejuv/Definitions/passwordtext.rb, PASSWORD_HASH[:Bulk]: "qol" turns on easyhms, nopoisondam...) by
    # each of their names, with the codes they turn on, so a league can allow or require a pack by its name.
    def code_packs
      @code_packs ||= begin
        bulk = defined?(PASSWORD_HASH) && PASSWORD_HASH.is_a?(Hash) && PASSWORD_HASH[:Bulk].is_a?(Hash) ? PASSWORD_HASH[:Bulk] : {}
        bulk.each_with_object({}) do |(name, data), out|
          next unless data.is_a?(Hash) && data[:components].is_a?(Array)
          codes = data[:components].map(&:to_s)
          ([name] + Array(data[:aliases])).each { |n| out[n.to_s] = codes }
        end
      end
    end

    # How a battle shares Mega Evolution and Gigantamax (Reborn's `mega_slots`): Rejuvenation has no option for it, so nothing is said.
    def mega_slots
      nil
    end

    # Mod packs whose settings a draft can limit (core/limits.rb): none known for Rejuvenation.
    def pack_settings
      {}
    end

    # Rejuvenation's online trades go through pbStartTrade too (Trading.rb), the other player's name as `onlineName`,
    # the argument after trainerName.
    def online_partner(rest)
      name = rest[0]
      name.nil? || name == false ? nil : name.to_s
    end

    # Its big fights are its gyms (and a Champion, should it gain one): nothing else to report.
    def big_fight?(_vs)
      false
    end

    def code_names(pw)
      main = pw.respond_to?(:password) ? pw.password : pw.respond_to?(:name) ? pw.name : nil
      aliases = pw.respond_to?(:aliases) ? Array(pw.aliases) : []
      ([main] + aliases).compact.map(&:to_s).uniq
    end
  end
end

# The Shift style's free switch (Scripts/Battle.rb, pbSwitch's "Handle Shift mode"): as the foe is about to send in
# its next Pokemon, the player is asked whether to change theirs and picks one through
# pbSwitchInBetween([0], true, true, :Replacement), its only call that's cancellable (a forced replacement isn't). The
# game offers it in every single trainer battle: its Battle Style option is saved but never read (@shiftStyle is
# always true), so there's no style to report, only the switches taken. A cancelled pick (-1) switches nothing.
DraftHook.around('PokeBattle_Battle', :pbSwitchInBetween, :watch) do |game, indices, lax, cancancel, agent|
  chosen = game.call(indices, lax, cancancel, agent)
  pick = chosen.is_a?(Array) ? chosen[0] : chosen
  DraftWatch.free_switch if indices == [0] && lax && cancancel && agent == :Replacement && pick.is_a?(Integer) && pick >= 0
  chosen
end
