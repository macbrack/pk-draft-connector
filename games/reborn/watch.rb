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
  # each as the battle names its opponent (opponent_of): the Glass Workstation gauntlet (map 734's event), two masked
  # fights then Shelly and Cain together, each trainer type used nowhere else (Scripts/Reborn/ttypetext.rb, trainertext.rb)
  BIG_FIGHTS = ['??? ?????', '??? ????? & ??? ?????', 'Bookworm Shelly & Pretty Boy Cain'].freeze

  class << self
    def fair_settings
      { 'difficulty' => battle_mode, 'codes' => code_groups.select { |sw, _| $game_switches && $game_switches[sw] }.map { |_, names| names } }
    end

    def battle_mode
      return nil unless $Settings.respond_to?(:battlestyle)
      mode = $Settings.respond_to?(:battleMode) && $game_switches ? BATTLE_MODES.find { |sw, _| $game_switches[sw] } : nil
      "#{mode ? mode.last : 'Reborn'} (#{$Settings.battlestyle.to_i == 1 ? 'Set' : 'Shift'})"
    end

    # How a battle lets the player use Mega Evolution and Gigantamax: AllGen's Split Mega/Gmax option (patch/Mods/
    # Split Mega and Gigantamax.rb, Options > "Split Mega/Gmax", $Settings.splitMegaGmax, 0 Off by default) makes them
    # one use each a battle ('apart'); off, the one Mega a battle is either ('shared'). nil without the option.
    def mega_slots
      return nil unless $Settings.respond_to?(:splitMegaGmax)
      $Settings.splitMegaGmax.to_i == 1 ? 'apart' : 'shared'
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

    # Mod packs whose settings a draft can limit (core/limits.rb): Reborn Tools (macbrack/pk-reborn-tools), when the
    # game runs it, with each of its settings as its mods act on it (within the draft's limits in a pack that keeps to
    # them, `follows`; the player's own choice in an older one): true or false for a switch, the amount or false (off)
    # for an amount, and for a setting of named values its worth or false (off). RebornSettings.reported says them so
    # from 1.32 (Candy Sell Value's Scaled 1, Zero 0); before it, RebornSettings.value, whose named values aren't sent.
    def pack_settings
      return candy_alone unless defined?(RebornSettings) && RebornSettings.respond_to?(:list) && RebornSettings.respond_to?(:value)
      read = RebornSettings.respond_to?(:reported) ? :reported : :value
      set = RebornSettings.list.to_h { |s| [s.tag.to_s, RebornSettings.send(read, s.tag)] }
                          .select { |_, v| v == true || v == false || v.is_a?(Integer) }
      version = defined?(RebornTools::VERSION) ? RebornTools::VERSION.to_s : nil
      { 'reborn-tools' => { 'version' => version, 'follows' => RebornSettings.respond_to?(:limit), 'set' => set }.compact }
    end

    # The Candy Multiplier works without the pack's core (its own 20x; the standalone mod from before the pack too),
    # where no limit reaches it: reported, so a draft that limits candies sees it.
    def candy_alone
      return {} unless defined?(CandyMultiplier) && CandyMultiplier.respond_to?(:multiplier)
      found = CandyMultiplier.multiplier
      found == false || found.is_a?(Integer) ? { 'reborn-tools' => { 'follows' => false, 'set' => { 'candy' => found } } } : {}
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

# An online trade with another player (Scripts/Online/Trade.rb): the Pokemon received comes from their game, so it's
# stamped with who it came from before it joins the party.
DraftHook.around('Scene_Trade', :execute_trade, :watch) do |game, *args|
  DraftWatch.guard do
    got = @theirchosen
    got.instance_variable_set(:@draft_from, ['online', @username.to_s]) if got
    DraftWatch.traded($Trainer.party[@index - 1], got, @username, true)
  end
  game.call(*args)
end

# The Shift style's free switch (Battle.rb, pbSwitch; AllGen's patch/Mods/Battle.rb the same): as the foe is
# about to send in its next Pokemon, the player is asked whether to change theirs, and picks one through
# pbSwitchPlayer(0, true, true). That's its only call that's both lax and cancellable for the player's own
# Pokemon: a forced replacement can't be cancelled and a switch on the player's turn isn't lax. A cancelled pick
# (-1) switches nothing.
DraftHook.around('PokeBattle_Battle', :pbSwitchPlayer, :watch) do |game, index, lax, cancancel|
  chosen = game.call(index, lax, cancancel)
  DraftWatch.free_switch if index == 0 && lax && cancancel && @shiftStyle && chosen.is_a?(Integer) && chosen >= 0
  chosen
end

# An online battle with another player (Scripts/Online/Battle_Online.rb): PokeBattle_OnlineBattle's own pbStartBattle
# plays it out (the base one it calls first only sets the battle up), so the link battle is read around it.
DraftHook.around('PokeBattle_OnlineBattle', :pbStartBattle, :link) do |game, *args|
  DraftWatch.linked(self) { game.call(*args) }
end

# Online play is a screen of its own (Scripts/Online/Connect&Register&Login&New.rb, Connect), opened from the
# Pokegear after a save: battles follow one another there without the map, and the game can close from it, or a
# dropped connection end it, losing what was seen since that save. So a link battle is posted as soon as
# start_battle hands the player's party back (restore_trainer_party; the one in battle is a healed copy), and the
# screen's frames look as the map's do while the party is home, so a failed post is tried again.
DraftHook.around('Connect', :restore_trainer_party, :tracker) do |game, *args|
  result = game.call(*args)
  DraftTracker.now
  result
end

DraftHook.around('Connect', :update, :tracker) do |game, *args|
  result = game.call(*args)
  lent = $Trainer.respond_to?(:storedOnlineParty) ? $Trainer.storedOnlineParty : nil
  DraftTracker.tick if lent.nil? || lent.empty?
  result
end
