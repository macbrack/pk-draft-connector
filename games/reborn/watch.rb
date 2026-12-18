# Fair play in Pokemon Reborn: its difficulty, its codes, its big fights, its free switches and its online trades (the
# rest is the engine's, games/rebornverse/watch.rb).
#
# The difficulty is the AllGen mod's Battle Mode (patch/Mods/AllGen Reborn.rb: Options > Battle Mode, kept in the
# game's options as $Settings.battleMode, 0 Reborn, 1 AllGen, 2 AnyGo). Battles read it from switches 3002-3004 (the
# trainer's team: +30 AllGen, +60 AnyGo, and the AI), which pbCheckDifficultySwitches sets from the option as a save
# loads and as the option changes, so the switches are what's reported: what the next battle is fought on. Reborn
# alone (no Battle Mode option) plays as Reborn. With it goes the Battle Style option (Scripts/Options.rb,
# $Settings.battlestyle: 0 Shift, free switching after a faint, 1 Set, none), as in "AnyGo (Set)": a league names a
# mode alone to allow either style, or both to require one. Its passwords (codes, Scripts/Reborn/RebornScripts.rb's PASSWORD_HASH, which the
# AllGen mod adds to) are each a game switch that's on while the code is. Several names can share a switch
# ("doublemoney", "moneybags" and "richboy" are one code), so each code is sent as every name it has. A pack
# ("qol", "easymode") turns on its codes one by one, so only those are sent as codes, and the packs are sent apart.
module DraftGame
  BATTLE_MODES = { 3004 => 'AnyGo', 3003 => 'AllGen', 3002 => 'Reborn' }.freeze   # each mode's switch
  BIG_FIGHTS = [].freeze   # each as the battle names its opponent (opponent_of)

  class << self
    def fair_settings
      { 'difficulty' => battle_mode, 'codes' => code_groups.select { |sw, _| $game_switches && $game_switches[sw] }.map { |_, names| names } }
    end

    def battle_mode
      return nil unless $Settings.respond_to?(:battlestyle)
      mode = $Settings.respond_to?(:battleMode) && $game_switches ? BATTLE_MODES.find { |sw, _| $game_switches[sw] } : nil
      "#{mode ? mode.last : 'Reborn'} (#{$Settings.battlestyle.to_i == 1 ? 'Set' : 'Shift'})"
    end

    # Its big fights besides gyms, the Elite Four and the Champion.
    def big_fight?(vs)
      BIG_FIGHTS.include?(vs)
    end

    # Its packs (BULK_PASSWORDS: "qol" turns on hardcap, easyhms...) by name, each with the codes it turns on that the
    # game has, so a league can allow or require a pack by its name. Worked out once.
    def code_packs
      @code_packs ||= begin
        table = defined?(PASSWORD_HASH) && PASSWORD_HASH.is_a?(Hash) ? PASSWORD_HASH : {}
        packs = defined?(BULK_PASSWORDS) && BULK_PASSWORDS.is_a?(Hash) ? BULK_PASSWORDS : {}
        packs.each_with_object({}) do |(name, codes), out|
          known = Array(codes).map(&:to_s).select { |c| table.key?(c) }
          out[name.to_s] = known unless known.empty?
        end
      end
    end

    # Each code's switch with every name it has, worked out once (the table doesn't change while the game runs).
    def code_groups
      @code_groups ||= begin
        table = defined?(PASSWORD_HASH) && PASSWORD_HASH.is_a?(Hash) ? PASSWORD_HASH : {}
        table.group_by { |_, sw| sw }.map { |sw, pairs| [sw, pairs.map { |name, _| name.to_s }] }
      end
    end
  end
end

module DraftWatch
  # An online trade with another player (Scripts/Online/Trade.rb): the Pokemon received comes from their game, so it's
  # stamped with who it came from before it joins the party.
  module OnlineTradeHook
    def execute_trade(*args)
      got = @theirchosen
      gave = $Trainer.party[@index - 1]
      DraftWatch.guard do
        got.instance_variable_set(:@draft_from, ['online', @username.to_s]) if got
        DraftWatch.traded(gave, got, @username, true)
      end
      super
    end
  end

  # The Shift style's free switch (Battle.rb, pbSwitch; AllGen's patch/Mods/Battle.rb the same): as the foe is
  # about to send in its next Pokemon, the player is asked whether to change theirs, and picks one through
  # pbSwitchPlayer(0, true, true). That's its only call that's both lax and cancellable for the player's own
  # Pokemon: a forced replacement can't be cancelled and a switch on the player's turn isn't lax. A cancelled pick
  # (-1) switches nothing.
  module FreeSwitchHook
    def pbSwitchPlayer(index, lax, cancancel)
      chosen = super
      DraftWatch.free_switch if index == 0 && lax && cancancel && @shiftStyle && chosen.is_a?(Integer) && chosen >= 0
      chosen
    end
  end
end

Scene_Trade.prepend(DraftWatch::OnlineTradeHook) if defined?(Scene_Trade)
PokeBattle_Battle.prepend(DraftWatch::FreeSwitchHook)
