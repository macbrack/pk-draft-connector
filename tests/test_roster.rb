# Draft roster (core/roster.rb, games/rejuvenation/battle.rb): reads the bot's roster message back through the link's
# webhook, keeps it on disk, and keeps the player's undrafted party members out of Rejuvenation's battles with the
# engine's unusable flag.
require_relative 'support/rejuvenation'
require 'tmpdir'

R = DraftRoster
# What the bot sends (poke-drafter gamesync.roster_text): bit n of the url-safe base64 bitset = species id n drafted.
def roster_text(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  R::PREFIX + [bits.pack('C*')].pack('m0').tr('+/', '-_')
end
DRAFTED = [1, 2, 3, 25, 26, 1021]

check("a roster's bitset reads back every drafted id and nothing else",
       (R.bits = R.parse(roster_text(DRAFTED))) && (0..1100).select { |n| R.drafted?(n) } == DRAFTED)
check("anything that isn't a v1 roster is no roster",
       [nil, "", "draft-roster v2 AA==", "hello", R::PREFIX + "not base64!"].none? { |t| R.parse(t) })
check("an empty roster (no picks yet) blocks nothing", (R.bits = R.parse(roster_text([]))) && !R.blocking? &&
       R.drafted?(25) && R.drafted?(0))
R.bits = nil
check("no roster blocks nothing", R.drafted?(25) && R.drafted?(999))

# What the fair play watch reports of the roster in use: a digest of the bitset, and how long Discord hasn't confirmed it.
check("no roster, nothing to report", R.report.nil?)
R.bits = R.parse(roster_text(DRAFTED))
r1 = R.report(R.instance_variable_get(:@launched) + 90)
check("a roster is reported by digest, unconfirmed since launch until Discord is read",
      r1['digest'] == R.digest(R.bits) && r1['digest'].match?(/\A\h{8}\z/) && r1['since'] == 90, r1.inspect)
check("another roster has another digest", R.digest(R.parse(roster_text(DRAFTED + [30]))) != r1['digest'])
check("the digest is FNV-1a of the bitset's bytes (the bot computes the same)", R.digest("abc".b) == '1A47E90B'.downcase)
R.instance_variable_set(:@read_at, 5000)
check("and since the last read once there is one", R.report(5030)['since'] == 30)
check("with the bitset itself, url-safe base64 as the bot writes it", R.report(5030)['bits'] == roster_text(DRAFTED)[R::PREFIX.length..])
R.instance_variable_set(:@read_at, nil)
R.bits = nil

# The base game's Pokemon with the engine's battle-only flag (Scripts/Rejuv/Battle/Battler.rb: attr_accessor :unusable).
Mon = Struct.new(:dexnum, :hp, :egg, :form) do
  attr_accessor :unusable
  attr_writer :trainerID
  def trainerID; @trainerID || 1; end   # the player's own catch unless set
  def isEgg?; egg; end
end
$Trainer = Struct.new(:name, :party, :id).new("Aby", [], 1)
$game_switches = {}
def _INTL(fmt, *a) fmt.gsub(/\{(\d)\}/) { a[$1.to_i - 1].to_s } end
$messages = []
module Kernel; def self.pbMessage(t) $messages << t end; end

# The engine around the hook: pbStartBattle runs the battle and clears the flag (Battle.rb, end of battle);
# pbFindNextUnfainted picks the lead by HP and eggs only.
class PokeBattle_Battle
  attr_accessor :decision, :seen, :partner_seen
  def initialize(party1 = [$Trainer.party]) @party1 = party1 end
  def pbStartBattle(canlose = false)
    @seen = $Trainer.party.map { |p| p.unusable ? :blocked : :free }
    @partner_seen = @party1[1]&.map { |p| p.unusable ? :blocked : :free }
    @lead = pbFindNextUnfainted($Trainer.party)
    $Trainer.party.each { |p| p.unusable = false if p.unusable }
    p_ = $Trainer.party
    p_.each { |m| m.remove_instance_variable(:@unusable) if m.instance_variable_defined?(:@unusable) }
    @decision = 1
  end
  attr_reader :lead
  def pbFindNextUnfainted(party, start = 0)
    (start...party.length).each { |i| return i if party[i] && party[i].hp > 0 && !party[i].isEgg? }
    -1
  end
end
DraftHook.install

R.bits = R.parse(roster_text(DRAFTED))
pika, rat, bulba, egg = Mon.new(25, 30, false), Mon.new(19, 20, false), Mon.new(1, 40, false), Mon.new(19, 1, true)
$Trainer.party = [rat, pika, egg, bulba]
battle = PokeBattle_Battle.new
check("undrafted party members are blocked for the battle, eggs and drafted ones left alone",
       battle.pbStartBattle == 1 && battle.seen == [:blocked, :free, :free, :free], battle.seen.inspect)
check("the lead is the first drafted Pokemon, not an undrafted one before it", battle.lead == 1)
check("nothing stays on the Pokemon afterwards (the save never keeps the flag)",
       $Trainer.party.none? { |p| p.instance_variable_defined?(:@unusable) })

$game_switches[:NotPlayerCharacter] = true
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("nothing is blocked while the player is another character", battle.seen.all?(:free))
$game_switches[:NotPlayerCharacter] = false

pika.hp = 0; bulba.hp = 0
battle = PokeBattle_Battle.new
check("no drafted Pokemon able to fight: the battle is lost at once, with a message",
       battle.pbStartBattle == 2 && battle.decision == 2 && battle.seen.nil? &&
       $messages.last == "Aby has no drafted Pokémon that can battle!")
check("and the flags come off", $Trainer.party.none? { |p| p.instance_variable_defined?(:@unusable) })

$Trainer.party = [Mon.new(1, 0, false), Mon.new(25, 0, false)]   # a fainted party: the engine's own rules
battle = PokeBattle_Battle.new
check("a party with nobody blocked is the engine's business", battle.pbStartBattle == 1)
pika.hp = 30; bulba.hp = 40
$Trainer.party = [rat, pika, egg, bulba]

rental = [Mon.new(19, 50, false)]   # a battle given a party that isn't $Trainer.party
battle = PokeBattle_Battle.new([rental])
battle.pbStartBattle
check("a battle with its own party blocks nothing (not even the player's party it doesn't use)",
       battle.decision == 1 && battle.seen.all?(:free) && !rental[0].instance_variable_defined?(:@unusable))

# Only the player's own Pokemon. The game lends teams by parking the player's real party (CharacterSwitch.rb,
# RejuvCustomScripts.rb, XenTower.rb, Selection.rb, OrgBattle.rb) and putting the lent one in $Trainer.party.
$game_variables = {}
Challenge = Struct.new(:bc)
BattleChallengeData = Struct.new(:inProgress, :oldParty)
$PokemonGlobal = Struct.new(:challenge, :pokemonSelectionOriginalParty).new
mine = $Trainer.party   # [rat, pika, egg, bulba]: rat is undrafted
lent_team = [Mon.new(19, 50, false), Mon.new(52, 50, false)]   # undrafted species, someone else's Pokemon
lent_team.each { |m| m.trainerID = 999 }   # pbLoadTrainer builds a lent team under its trainer's ID
tower_team = [Mon.new(19, 50, false)]   # Xen Tower's picks may carry the player's ID; the tower has its own flag
$xen = false
def xenTowerInProgress; $xen; end
lend = lambda do |name, park, unpark, team = lent_team|
  park.call
  $Trainer.party = team
  battle = PokeBattle_Battle.new
  battle.pbStartBattle
  check("#{name}: the lent team is never blocked", battle.decision == 1 && battle.seen.all?(:free), battle.seen.inspect)
  $Trainer.party = mine
  unpark.call
end
lend.("a cutscene's team swap (teamSwap)", -> { $game_variables[:PlayerDataBackup] = [mine] }, -> {})
lend.("a rental team (TempPartyStorage)", -> { $game_variables[:TempPartyStorage] = mine },
      -> { $game_variables[:TempPartyStorage] = [] })
lend.("Xen Tower", -> { $game_variables[:PlayerDataBackup] = [mine]; $xen = true },
      -> { $game_variables[:PlayerDataBackup] = []; $xen = false }, tower_team)
lend.("a Battle Factory run", -> { $PokemonGlobal.challenge = Challenge.new(BattleChallengeData.new(true, mine)) },
      -> { $PokemonGlobal.challenge = nil })

$game_variables[:PlayerDataBackup] = [mine]   # a team swap put back: the game restores the very same array
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("after a team swap is put back the player's own team is blocked again", battle.seen == [:blocked, :free, :free, :free])
catch = Mon.new(19, 10, false)   # the backup stays behind; a same-size selection then replaces the party array
$Trainer.party = [bulba, pika, catch]
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("a team swap's leftover backup never frees the player's later Pokemon", battle.seen == [:free, :free, :blocked],
       battle.seen.inspect)
$Trainer.party = [catch, Mon.new(1, 10, false)]   # even once none of the old party is left in it
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("not even once the whole party is new", battle.seen == [:blocked, :free], battle.seen.inspect)
$Trainer.party = mine

$PokemonGlobal.challenge = Challenge.new(BattleChallengeData.new(true, mine))
$Trainer.party = [rat, pika]   # the Battle Tower: Pokemon the player chose from their own party
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("the Battle Tower's picks are the player's own and still blocked", battle.seen == [:blocked, :free])
$PokemonGlobal.challenge = nil
$PokemonGlobal.pokemonSelectionOriginalParty = mine
$Trainer.party = [pika, rat]   # a Pokemon selection (Selection.rb): part of the player's own party
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("a Pokemon selection is the player's own and still blocked", battle.seen == [:free, :blocked])
$PokemonGlobal.pokemonSelectionOriginalParty = nil
$Trainer.party = mine

rentals = [Mon.new(52, 40, false)]   # Chapter 15 training rentals, handed over alongside the player's own team
$game_variables[543] = rentals
$Trainer.party = [rat, rentals[0], pika]
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("Chapter 15 training rentals are never blocked, the player's own beside them are",
       battle.seen == [:blocked, :free, :free], battle.seen.inspect)
$game_variables.delete(543)
$Trainer.party = mine

partner = [Mon.new(52, 50, false), Mon.new(19, 50, false)]   # a partner trainer's team in a double battle
battle = PokeBattle_Battle.new([mine, partner])
battle.pbStartBattle
check("a partner's Pokemon in a double battle are never blocked, the player's own are",
       battle.seen == [:blocked, :free, :free, :free] && battle.partner_seen == [:free, :free], battle.partner_seen.inspect)

# A species in two families (regional forms drafted on their own): the roster's forms line names the other family's.
R.bits = R.parse(roster_text(DRAFTED))
R.forms = R.parse_forms('draft-forms v1 26:1,52:0')
check("a form the forms line names is kept out, the species' other forms and any form asked for as nil are not",
      !R.drafted?(26, 1) && R.drafted?(26, 0) && R.drafted?(26) && R.drafted?(25, 1) && !R.drafted?(52, 1))
check("a forms line with anything else in it keeps only the pairs it can read",
      R.parse_forms('draft-forms v1 26:1,x:2,7,:3,8:') == { R.form_key(26, 1) => true } &&
        R.parse_forms('draft-forms v2 26:1') == {} && R.parse_forms(nil) == {})
alolan_raichu, raichu = Mon.new(26, 30, false, 1), Mon.new(26, 30, false, 0)
$Trainer.party = [alolan_raichu, raichu]
battle = PokeBattle_Battle.new
check("Alolan Raichu, the other family's, is blocked; Raichu, the trainer's own, battles",
      battle.pbStartBattle == 1 && battle.seen == [:blocked, :free], battle.seen.inspect)
$Trainer.party = [rat, pika, egg, bulba]
R.forms = {}

R.bits = nil
battle = PokeBattle_Battle.new
battle.pbStartBattle
check("without a roster nothing is blocked", battle.seen.all?(:free))

# Reading the roster: through the link's webhook, kept on disk, again when the link names a new roster.
fetched = []
DraftHTTP.singleton_class.send(:define_method, :get) do |url|
  fetched << url
  embeds = (@embeds || []).map { |e| %({"description":#{DraftHTTP.json_str(e)}}) }.join(',')
  @answer && %({"id":"1","content":#{DraftHTTP.json_str(@answer)},"embeds":[#{embeds}]})
end
def R.embeds=(v) DraftHTTP.instance_variable_set(:@embeds, v) end
def R.answer=(v) DraftHTTP.instance_variable_set(:@answer, v) end
look = ->(now) { R.look(now); R.thread&.join }
link = nil
DraftTracker.singleton_class.send(:define_method, :link) { link }

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    R.roster_id = nil; R.bits = nil; R.next_read = 0
    link = { 'webhook' => 'https://discord.com/api/webhooks/1/x', 'code' => 'c' }
    look.(1000)
    check("a link file without a roster reads nothing and blocks nothing", fetched.empty? && R.bits.nil?)

    link = link.merge('roster' => '555')
    R.answer = roster_text(DRAFTED)
    look.(1000)
    check("reads the roster message through the webhook",
           fetched == ['https://discord.com/api/webhooks/1/x/messages/555'] && R.drafted?(25) && !R.drafted?(19))
    check("and keeps it on disk", File.read(R::CACHE_FILE) == "555\n#{roster_text(DRAFTED)}\n#{R.sign(link, '555', roster_text(DRAFTED))}\n")
    look.(1000 + R::READ_EVERY - 1)
    check("not read again within #{R::READ_EVERY} s", fetched.length == 1)

    R.answer = nil   # offline
    look.(1000 + R::READ_EVERY)
    check("a failed read keeps the roster it has", fetched.length == 2 && R.drafted?(25))
    look.(1000 + R::READ_EVERY + 30)
    check("and tries again a minute later, not sooner", fetched.length == 2)
    R.answer = roster_text([19])
    look.(1000 + R::READ_EVERY + R::RETRY_AFTER)
    check("a changed roster takes over", fetched.length == 3 && R.drafted?(19) && !R.drafted?(25))

    R.roster_id = nil; R.bits = nil   # a restart, offline: the saved roster blocks from the first battle
    R.answer = nil
    look.(5000)
    check("after a restart the saved roster holds while offline", R.drafted?(19) && !R.drafted?(25))

    R.answer = roster_text([19, 20])   # the roster message with its forms line as an embed
    R.embeds = ['draft-forms v1 19:1,20:1', 'draft-update v1 1.0.0 1700000000']
    R.next_read = 0
    look.(5000)
    check("the forms line comes as an embed of the roster message",
          !R.drafted?(19, 1) && R.drafted?(19, 0) && !R.drafted?(20, 1))
    check("and is kept on disk with it", File.read(R::CACHE_FILE).include?("#{roster_text([19, 20])}\tdraft-forms v1 19:1,20:1\n"))
    R.roster_id = nil; R.bits = nil; R.forms = {}
    R.answer = nil
    look.(5000)
    check("so it holds after a restart while offline", R.drafted?(19, 0) && !R.drafted?(19, 1))
    R.answer = roster_text([19])
    R.embeds = nil
    R.next_read = 0
    look.(5000)
    check("a roster without one lets every form battle", R.drafted?(19, 1) && R.forms.empty?)
    R.answer = nil

    link = link.merge('roster' => '777')   # a new /gamelink: the old roster isn't this one's
    look.(5001)
    check("a new roster message drops the saved roster of the old one", R.bits.nil? && fetched.last.end_with?('/777'))
    R.instance_variable_set(:@read_at, 4000)   # another save's link: its roster was not confirmed by the last save's read
    link = link.merge('roster' => '888')
    look.(5002)
    check("switching to another save's link forgets when the last one was read", R.instance_variable_get(:@read_at).nil? ||
          R.instance_variable_get(:@read_at) != 4000)

    # Opening the party or PC reads at once, but never more than once in SOON_GAP seconds.
    R.answer = roster_text([25])
    reads = fetched.length
    R.soon(5002 + R::SOON_GAP - 1); R.thread&.join
    check("a read asked for at once waits #{R::SOON_GAP} s after the last", fetched.length == reads)
    R.soon(5002 + R::SOON_GAP); R.thread&.join
    check("and then reads, well before the minute is up", fetched.length == reads + 1 && R.drafted?(25))
    class PokemonScreen; def pbPokemonScreen; :party; end; end
    class PokemonStorageScreen; def pbStartScreen(mode); mode; end; end
    DraftHook.install
    R.answer = roster_text([19])
    opened = PokemonScreen.new.pbPokemonScreen
    R.thread&.join
    check("opening the party reads the roster", opened == :party && fetched.length == reads + 2 && R.drafted?(19))
    R.instance_variable_set(:@tried_at, 0)
    opened = PokemonStorageScreen.new.pbStartScreen(2)
    R.thread&.join
    check("and so does opening the PC", opened == 2 && fetched.length == reads + 3)
  end
end

# The overworld drives it, and a fault switches it off instead of stopping the game.
looks = 0
R.singleton_class.send(:define_method, :look) { |*a| looks += 1 }
R.instance_variable_set(:@looked, true)   # the first frame of a launch looks at once: that's checked below
class Scene_Map; def update; @ran = (@ran || 0) + 1; end; attr_reader :ran; end
DraftHook.install
scene = Scene_Map.new
(R::CHECK_EVERY * 2).times { scene.update }
check("Scene_Map#update looks every #{R::CHECK_EVERY} frames", looks == 2 && scene.ran == R::CHECK_EVERY * 2)
R.singleton_class.send(:define_method, :look) { |*a| looks += 1; raise NoMethodError, "broken" }
(R::CHECK_EVERY * 2).times { scene.update }
check("a fault switches it off", R.off && looks == 3)

# The first frame of a launch looks at once, so a loaded save has its marks from the start.
R.off = false
R.instance_variable_set(:@looked, false); R.instance_variable_set(:@frames, 0)
looks = 0
scene.update
check("the first frame of a launch looks at once", looks == 1)
scene.update
check("and then every #{R::CHECK_EVERY} frames", looks == 1)


# A damaged byte in the cache (a crash mid-write, a sync tool, an editor's encoding) used to raise on every read, so
# the roster never loaded from it and every read from Discord failed to be kept: no blocking at all that session.
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    sl = { 'webhook' => 'https://discord.com/api/webhooks/1/x' }
    good = "#{R::PREFIX}#{[[1 << 3].pack('C*')].pack('m0')}"
    File.binwrite(R::CACHE_FILE, "555\n#{good}\n#{R.sign(sl, '555', good)}\n\xFF\xFE\n".b)
    check("a damaged cache still gives the rosters it holds", R.load_cache('555', sl) == [[8].pack('C*'), {}])
    check("a roster edited by hand is ignored, and read again from Discord",
          (File.binwrite(R::CACHE_FILE, File.binread(R::CACHE_FILE).sub('CA==', 'f/8=')) && R.load_cache('555', sl).nil?))
    check("so is one signed with another link's secret",
          (File.binwrite(R::CACHE_FILE, "555\n#{good}\n#{R.sign(sl, '555', good)}\n") &&
           R.load_cache('555', sl) == [[8].pack('C*'), {}] && R.load_cache('555', { 'webhook' => 'https://discord.com/api/webhooks/2/y' }).nil?))
    check("and a cache from before signing", (File.binwrite(R::CACHE_FILE, "555\n#{good}\n") && R.load_cache('555', sl).nil?))
    R.save_cache('556', "#{R::PREFIX}AA==", sl)
    check("and is written whole again", R.cached.keys == %w[556] &&
          File.read(R::CACHE_FILE, encoding: 'utf-8').valid_encoding?)
    File.binwrite(DraftUpdate::CACHE_FILE, "\xFF\n555 1.12.0 5000 #{DraftUpdate.sign(sl, '555', '1.12.0', '5000')}\n".b)
    check("the draft's required version is read past a damaged byte too", DraftUpdate.cached(sl) == { '555' => ['1.12.0', 5000] })
  end
end
