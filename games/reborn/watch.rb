# Fair play in Pokemon Reborn: its codes and its online trades (the rest is the engine's, games/rebornverse/watch.rb).
#
# Reborn has no difficulty setting: its passwords (codes, Scripts/Reborn/RebornScripts.rb's PASSWORD_HASH, which the
# AllGen mod adds to) set it, each a game switch that's on while the code is. Several names can share a switch
# ("doublemoney", "moneybags" and "richboy" are one code), so each code is sent as every name it has. A pack
# ("qol", "easymode") turns on its codes one by one, so only those are sent as codes, and the packs are sent apart.
module DraftGame
  class << self
    def fair_settings
      { 'difficulty' => nil, 'codes' => code_groups.select { |sw, _| $game_switches && $game_switches[sw] }.map { |_, names| names } }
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
end

Scene_Trade.prepend(DraftWatch::OnlineTradeHook) if defined?(Scene_Trade)
