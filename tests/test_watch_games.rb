# Fair play in each game's own terms: Rejuvenation's difficulty and codes (games/rejuvenation/watch.rb) and
# Tectonic's hooks (games/tectonic/watch.rb: its debug menus, saving and loading, Cable Club trades, plugin folders,
# and the setup run its install needs), against stand-ins for the games' own classes. Each game's script is loaded
# in a process of its own.
require_relative 'support/check'
require 'open3'

if ARGV[0] == 'rejuvenation'
  require_relative 'support/rejuvenation'
  # Rejuv/Battle/Difficulty Modes.rb: the DifficultyModes variable; Scripts/Passwords.rb: the codes that are on.
  PasswordData = Struct.new(:password, :aliases)
  $on = []
  def pbActivePasswords; $on; end
  $game_variables = { DifficultyModes: 0 }
  check("Rejuvenation: Normal difficulty and no codes", DraftGame.fair_settings == { 'difficulty' => 'Normal', 'codes' => [] })
  $game_variables[:DifficultyModes] = 1
  $on = [PasswordData.new('fullivs', %w[31ivs allivs]), PasswordData.new('nopoisondam', nil)]
  check("Rejuvenation: Casual, and each code on with its aliases", DraftGame.fair_settings ==
        { 'difficulty' => 'Casual', 'codes' => [%w[fullivs 31ivs allivs], ['nopoisondam']] })
  PASSWORD_HASH = { Bulk: { 'qol' => { name: 'qol', aliases: ['comfort'], components: %w[easyhms pinata] },
                            'broken' => 'not a pack' } }
  check("Rejuvenation: its packs by every name, with their codes", DraftGame.code_packs ==
        { 'qol' => %w[easyhms pinata], 'comfort' => %w[easyhms pinata] })
  check("Rejuvenation: an online trade names the other player", DraftGame.online_partner(['Josh', nil]) == 'Josh' &&
        DraftGame.online_partner([]).nil? && DraftGame.online_partner([false]).nil?)
  $game_variables[:DifficultyModes] = 2
  check("Rejuvenation: Intense", DraftGame.fair_settings['difficulty'] == 'Intense')
  check("Rejuvenation: the game's version is GAME_VERSION",
        (Object.const_set(:GAME_VERSION, '13.5.0') && DraftGame.game_version) == '13.5.0')

  # Rejuvenation keeps each side of a battle as a list of parties (PokemonBossBattle.rb: @party2[0] is the foe's).
  Foe = Struct.new(:species)
  class PokeBattle_Battle
    def initialize(party2, opponent = nil) @party1, @party2, @opponent = [[]], party2, opponent end
    def pbStartBattle(canlose = false) :fought end
    def pbSwitchInBetween(indices, lax, cancancel, agent) [$pick] * indices.length end
  end
  DraftHook.install
  b = PokeBattle_Battle.new([[]], [:foe])
  taken = -> { DraftWatch.instance_variable_get(:@switches) }
  $pick = 2
  b.pbSwitchInBetween([0, 1], true, false, :Replacement)   # a forced replacement after a faint
  b.pbSwitchInBetween([0], true, false, :Replacement)
  $pick = -1
  b.pbSwitchInBetween([0], true, true, :Replacement)       # the Shift offer, declined
  check("Rejuvenation: a forced replacement or a declined offer is no free switch", taken.() == 0, taken.().inspect)
  $pick = 2
  check("Rejuvenation: the Shift offer taken is a free switch, and the pick goes through",
        b.pbSwitchInBetween([0], true, true, :Replacement) == [2] && taken.() == 1, taken.().inspect)
  DraftWatch.instance_variable_set(:@switches, 0)
  wild = PokeBattle_Battle.new([[Foe.new(:RATTATA)]])
  check("Rejuvenation: a wild battle starts and names its Pokemon from the foe's party",
        wild.pbStartBattle == :fought && DraftGame.opponent_of(wild) == 'wild RATTATA')
  check("Rejuvenation: an empty foe side is just 'wild'", DraftGame.opponent_of(PokeBattle_Battle.new([[]])) == 'wild')
  # HiddenMoves.rb and Utilities.rb: pbCheckMove finds the Pokemon (or :Trainer for a golden item), and in debug mode
  # with Ctrl held answers :Debug; the badge a move needs is HM_TO_BADGE's, the HM getTMFromMove's (an item id).
  $ctrl = false
  HIDDENMOVESCOUNTBADGES = false
  HM_TO_BADGE = { CUT: 1 }.freeze
  def getTMFromMove(move) { CUT: :HM01 }[move] end
  $held = []
  $PokemonBag = Object.new.tap { |b| b.define_singleton_method(:pbHasItem?) { |i| $held.include?(i) } }
  def pbCheckMove(move) $ctrl ? :Debug : nil end
  def Kernel.pbCut() pbCheckMove(:CUT) ? true : false end
  DraftHook.install
  DraftGame.define_singleton_method(:map_name) { 'Goldenwood Forest' }
  $PokemonGlobal = Object.new   # the save's record of what fair play saw goes on it
  DraftGame.define_singleton_method(:play_time) { 60 }
  $badges = [1]
  DraftGame.define_singleton_method(:badges) { $badges }
  cuts = -> { (DraftWatch.ledger || {}).fetch('events', []).select { |e| e['k'] == 'field_move' } }
  check("Rejuvenation: no Pokemon for Cut and no Ctrl, no cut and nothing noted", !Kernel.pbCut && cuts.().empty?)
  $ctrl = true
  $held = [:HM01]
  check("Rejuvenation: debug mode's Ctrl cutting with HM01 and the badge isn't noted", Kernel.pbCut && cuts.().empty?)
  $held = []
  $badges = []
  DraftGame.define_singleton_method(:map_name) { 'Route 2' }
  check("Rejuvenation: without them it is, naming both",
        Kernel.pbCut && cuts.().map { |e| [e['move'], e['map'], e['lacks']] } ==
        [['CUT', 'Route 2', ['HM01', 'badge 2']]], cuts.().inspect)
  DraftGame.define_singleton_method(:opponent_of) { |_| raise 'boom' }
  check("Rejuvenation: whatever fair play can't read, the battle still starts", wild.pbStartBattle == :fought)
  exit
elsif ARGV[0] == 'tectonic'
  require_relative 'support/tectonic'
  W = DraftWatch
  $t = 100
  DraftGame.define_singleton_method(:play_time) { $t }
  class Pokemon
    attr_accessor :species, :form, :level, :personalID, :exp, :iv, :ev, :moves, :item_id, :owner
    def initialize(species, level, owner = nil, with_moves = true, recheck_form = true, aestheticsRandomness: false)
      @species, @level, @form, @personalID, @exp, @iv, @ev, @moves = species, level, 0, rand(2**32), 1, {}, {}, []
    end
    def egg?; false; end
  end
  DraftHook.install
  module GameData
    class Species
      def self.try_get(sym) Struct.new(:id_number).new(sym.to_s.length) end
    end
  end
  class CommandMenuList
    def initialize(keys) @keys = keys end
    def getCommand(index) @keys[index] end
  end
  DraftHook.install
  def pbDebugMenu(show_all = true)
    $Trainer.party << Pokemon.new(:MEW, 50) if CommandMenuList.new(%w[addpokemon]).getCommand(0) == 'addpokemon'
  end
  module PokemonDebugMixin
    def pbPokemonDebug(pkmn, pkmnid, heldpoke = nil, settingUpBattle = false) pkmn.level = 100 end
  end
  DraftHook.install
  class PokemonPartyScreen; include PokemonDebugMixin; end
  def pbStartTrade(pokemonIndex, newpoke, nickname, trainerName, trainerClass = :X, heldItem: nil)
    $held_item = heldItem
    $Trainer.party[pokemonIndex] = Pokemon.new(newpoke, 10)
  end
  Owner = Struct.new(:name)
  Trainer = Struct.new(:name, :id, :party, :money)
  Box = Struct.new(:pokemon)
  $Trainer = Trainer.new('Aby', 1, [Pokemon.new(:RATTATA, 5)], 100)
  $PokemonStorage = Struct.new(:boxes).new([Box.new([nil])])
  $PokemonGlobal = Struct.new(:day_care).new(nil)
  $game_system = Struct.new(:save_count).new(1)

  # The plugin loads before these stand-ins exist, so the hooks that go on Game and CableClub are put on now, as the
  # game would have had them in place first.
  module Game
    def self.save(save_file = nil, safe: false) $game_system.save_count += 1; true end
    def self.load(save_data) true end
  end
  module CableClub
    def self.do_trade(index, you, your_pkmn) $Trainer.party[index] = your_pkmn end
  end
  DraftHook.install

  link = { 'trainer' => 'Aby', 'code' => 'x' }
  look = -> { W.look(link, DraftGame.held) }
  take = -> { out = W.ledger['events'].dup; W.acked(out.length, [], W.ledger); look.(); out.reject { |e| e['k'] == 'fight' } }
  Named = Struct.new(:name)
  $Trainer.party[0].ev = { HP: 1, ATTACK: 2, DEFENSE: 3, SPECIAL_ATTACK: 4, SPECIAL_DEFENSE: 5, SPEED: 6 }
  $Trainer.party[0].define_singleton_method(:items) { %i[ORANBERRY LEFTOVERS] }
  $Trainer.party[0].define_singleton_method(:nature) { Named.new('Adamant') }
  $Trainer.party[0].moves = [Named.new('Tackle')]
  look.(); take.()
  mon = W.ledger['baseline']['mons'][0]
  check("Tectonic: the baseline names what the game's data names (every held item), EVs in the stats' order",
        mon['at'] == 'Party' && mon['ev'] == [1, 2, 3, 4, 5, 6] && mon['nature'] == 'Adamant' &&
        mon['item'] == 'ORANBERRY, LEFTOVERS' &&
        mon['moves'] == ['Tackle'] && W.ledger['baseline']['money'] == 100, mon.inspect)

  pbDebugMenu
  look.()
  e = take.()
  check("Tectonic: the debug menu, its command and what it made",
        e.map { |x| [x['k'], x['c'] || x['o']] } == [%w[debug_menu open], %w[debug_menu addpokemon], %w[new debug]], e.inspect)
  PokemonPartyScreen.new.pbPokemonDebug($Trainer.party[0], 0)
  e = take.()
  check("Tectonic: the debug screen of the party, PC and battle setup (one mixin)",
        e.length == 1 && e[0]['k'] == 'debug_pokemon' && e[0]['c'] == ['level'], e.inspect)
  pbStartTrade(0, :PIKACHU, 'P', 'Joey', :X, heldItem: :ORANBERRY)
  look.()
  e = take.()
  check("Tectonic: an in-game trade, its keywords passed on", $held_item == :ORANBERRY && e[0]['k'] == 'trade' &&
        e[1]['o'] == 'trade', e.inspect)
  CableClub.do_trade(0, Owner.new('Josh'), Pokemon.new(:EEVEE, 20).tap { |m|
    m.remove_instance_variable(:@draft_from)
    m.owner = Struct.new(:id, :name).new(4242, 'Kim')
  })
  look.()
  e = take.()
  check("Tectonic: a Cable Club trade, with the other player", e[0]['online'] && e[0]['with'] == 'Josh' &&
        e[1]['o'] == 'online', e.inspect)
  check("Tectonic: and each Pokemon's original trainer (Pokemon::Owner) and personal ID",
        e[0]['got']['ot'] == 'Kim' && e[0]['got']['tid'] == 4242 && e[0]['got']['pid'].is_a?(Integer) &&
        e[0]['gave']['o'].is_a?(String), e[0].inspect)
  Game.save
  $t = 100
  Game.load({})
  check("Tectonic: saving and loading are watched", W.ledger['events'].empty? && W.ledger['saved'].nil?)
  $game_system.save_count += 1
  Game.save
  $game_system.save_count += 3
  $t = 4000
  Game.load({})
  check("Tectonic: saves without the connector are reported", take.().map { |x| [x['k'], x['saves']] } == [['offline', 3]])

  # Its battles (PokeBattle_Battle, the engine's): a gym is a won trainer battle then a badge.
  class PokeBattle_Battle
    attr_reader :opponent
    def initialize(opponent) @opponent = opponent end
    def pbStartBattle; @decision = 1; end
  end
  DraftHook.install
  badges = []
  $Trainer.define_singleton_method(:badges) { badges }
  PokeBattle_Battle.new([Struct.new(:full_name).new('Leader Helena')]).pbStartBattle
  badges[0] = true
  look.()
  e = take.()
  win = e.find { |x| x['k'] == 'win' }
  check("Tectonic: a gym win, with its badge and team", [win['kind'], win['vs'], win['badge'], win['b']] ==
        ['gym', 'Leader Helena', 0, 1] && win['team'].map { |m| m['s'] } == %w[EEVEE MEW], e.inspect)

  # A Cable Club battle (Chasm Cable Club's PokeBattle_CableClub, played out by the base pbStartBattle): a link battle,
  # read with the team and the other player's ids, and none of a trainer battle's reports.
  class PokeBattle_CableClub < PokeBattle_Battle
    def initialize(opponent, mine, theirs) super(opponent); @party1, @party2 = mine, theirs end
  end
  theirs = Pokemon.new(:ONIX, 50).tap { |m| m.personalID = 99 }
  PokeBattle_CableClub.new([Struct.new(:full_name).new('Josh')], [$Trainer.party[0]], [theirs]).pbStartBattle
  e = take.()
  link = e.find { |x| x['k'] == 'link' }
  check("Tectonic: a Cable Club battle is a link battle, with the other side's ids",
        link && link['vs'] == 'Josh' && link['result'] == 'won' && link['team'].length == 1 &&
          link['team'][0]['pid'] && link['foe'].map { |m| m['pid'] } == [99] && e.none? { |x| x['k'] == 'fight' },
        e.inspect)

  Dir.mktmpdir do |dir|
    Dir.chdir(dir) do
      FileUtils.mkdir_p(['Data', 'Plugins/Chasm Battle', 'Plugins/My Cheats', 'Plugins/Draft Connector',
                         'Plugins/Draft Connector Cheats'])
      File.write('Data/Scripts.rxdata', 'x')
      File.write('Plugins/Chasm Battle/a.rb', 'a')
      File.write('Plugins/My Cheats/b.rb', 'b')
      File.write('Plugins/Draft Connector/c.rb', 'c')
      files = DraftGame.game_files
      check("Tectonic: each plugin folder is a mod, the connector's own left out",
            files['mods'].map(&:first) == ['Plugins/Chasm Battle', 'Plugins/Draft Connector Cheats', 'Plugins/My Cheats'] &&
            files['game'].match?(/\A\h{8}\z/), files['mods'].inspect)
      compiled = lambda do |connector, other = 'b'|
        File.binwrite('Data/PluginScripts.rxdata', Marshal.dump([['Chasm Battle', { name: 'Chasm Battle' }, [['a.rb', other]]],
                                                                 ['Draft Connector', { version: connector }, [['c.rb', connector]]]]))
        DraftGame.game_files['game']
      end
      check("Tectonic: the compiled plugins count as the game's, the connector's own entry left out",
            compiled.('1.21.0') == compiled.('1.22.0') && compiled.('1.21.0') != compiled.('1.21.0', 'cheat') &&
              compiled.('1.21.0') != files['game'])
      File.write('Data/PluginScripts.rxdata', 'not compiled plugins')
      check("Tectonic: a compiled plugins file that can't be read is taken whole", DraftGame.game_files['game'] != files['game'])
      $DEBUG = true
      File.write('Data/PluginScripts.rxdata', 'compiled')
      check("Tectonic: a debug launch that compiled the plugins is the install's setup run", DraftGame.setup_run?)
      $DEBUG = false
    end
  end
  exit
end

%w[rejuvenation tectonic].each do |game|
  out, st = Open3.capture2e(RbConfig.ruby, __FILE__, game)
  puts out
  check("#{game}'s checks ran", st.success?)
end
