# Draft update (core/update.rb): a draft that requires the newest connector says so beside the roster; an older
# connector tells the player on the overworld and, from the time the bot gives (an hour after the release), keeps the
# player's own Pokemon out of battles until it's updated. Shown on Rejuvenation's build; the other games' battles
# ask the same DraftRoster.keeping? and battles? (tests/test_reborn.rb, tests/test_tectonic.rb).
require_relative 'support/rejuvenation'
require 'tmpdir'

U = DraftUpdate
R = DraftRoster
def roster_body(content, need = nil)
  embeds = need ? %([{"type":"rich","description":"#{U::PREFIX}#{need[0]} #{need[1]}"}]) : '[]'
  %({"id":"555","content":#{DraftHTTP.json_str(content)},"embeds":#{embeds}})
end

$version = '1.11.0'
DraftGame.define_singleton_method(:connector_version) { $version }

check("the requirement is read from the roster message's embed", U.parse(roster_body('x', ['1.12.0', 5000])) ==
      ['1.12.0', 5000])
check("a message with no embed, or another kind, requires nothing",
      U.parse(roster_body('x')).nil? && U.parse('{"description":"draft-update v2 1.12.0 5"}').nil?)
check("the roster itself still reads as before beside it",
      R.content(roster_body('draft-roster v1 AA==', ['1.12.0', 5])) == 'draft-roster v1 AA==')

U.need = ['1.12.0', 5000]
check("an older connector is out of date, the same or newer isn't",
      U.outdated? && ($version = '1.12.0') && !U.outdated? && ($version = '1.12.3') && !U.outdated?)
$version = 'test'
check("a build without a release version is never out of date", !U.outdated?)
$version = '1.11.9'
check("out of date but within the hour: battles go on", U.outdated? && !U.locked?(4999))
check("and from the time the bot gave they don't", U.locked?(5000))
check("the player is told how long they have, then why they can't battle",
      U.message(4000).include?("Update within 17 minutes") && U.message(5000).include?("can't battle until you update"))
check("in the message box's red (colour 2), both before and after the hour",
      U.message(4000).start_with?('\\c[2]') && U.message(5000).start_with?('\\c[2]'))
U.need = nil
check("no requirement: nothing to do", !U.outdated? && !U.locked?(9_999_999_999))
check("a requirement dropped mid-battle (the roster thread) never raises",
      !U.locked?(5000, nil) && U.message(5000, nil) == "")

# Battles, once the hour is up: the player's own Pokemon all kept out, drafted or not, with the reason.
Mon = Struct.new(:dexnum, :hp, :egg, :form) do
  attr_accessor :unusable
  def trainerID; 1; end
  def isEgg?; egg; end
end
$Trainer = Struct.new(:name, :party, :id).new("Aby", [], 1)
$game_switches = {}
$messages = []
module Kernel; def self.pbMessage(t) $messages << t end; end
class PokeBattle_Battle
  attr_accessor :decision, :seen
  def initialize(party1 = [$Trainer.party]) @party1 = party1 end
  def pbStartBattle(canlose = false)
    @seen = $Trainer.party.map { |p| p.unusable ? :blocked : :free }
    @decision = 1
  end
  def pbFindNextUnfainted(party, start = 0)
    (start...party.length).each { |i| return i if party[i] && party[i].hp > 0 && !party[i].isEgg? }
    -1
  end
end
DraftHook.install

R.bits = nil   # no roster yet: only the update keeps anyone out
pika, rat = Mon.new(25, 30, false), Mon.new(19, 20, false)
$Trainer.party = [pika, rat]
U.need = ['1.12.0', Time.now.to_i + 3600]
battle = PokeBattle_Battle.new
check("within the hour nothing is blocked", battle.pbStartBattle == 1 && battle.seen == [:free, :free])
U.need = ['1.12.0', Time.now.to_i - 1]
battle = PokeBattle_Battle.new
check("past it the battle is lost at once, saying why",
      battle.pbStartBattle == 2 && $messages.last.include?("update the Pokémon Draft Connector to 1.12.0") &&
        $messages.last.start_with?('\\c[2]'),
      $messages.last.to_s)
check("and nothing stays on the Pokemon", $Trainer.party.none? { |p| p.instance_variable_defined?(:@unusable) })
$game_switches[:NotPlayerCharacter] = true
battle = PokeBattle_Battle.new
check("never while the player is another character", battle.pbStartBattle == 1)
$game_switches[:NotPlayerCharacter] = false
$version = '1.12.0'
battle = PokeBattle_Battle.new
check("updated: the battle goes on", battle.pbStartBattle == 1 && battle.seen == [:free, :free])
$version = '1.11.9'

# Telling the player: on the overworld, only when nothing else is going on, then again after a battle.
Interp = Struct.new(:running) { def running?; running; end }
$game_temp = Struct.new(:message_window_showing).new(false)
$game_player = Struct.new(:moving) { def moving?; moving; end }.new(false)
$game_system = Struct.new(:map_interpreter).new(Interp.new(false))
frames = ->(n = U::CHECK_EVERY) { n.times { U.tick } }
$messages.clear
U.need = ['1.12.0', Time.now.to_i + 3600]
U.due = true; U.told_locked = false
$game_system.map_interpreter.running = true
frames.()
check("never while an event runs", $messages.empty?)
$game_system.map_interpreter.running = false
frames.()
check("told once things are quiet, in red", $messages.length == 1 && $messages[0].include?("Update within") &&
                                           $messages[0].start_with?('\\c[2]'))
frames.(U::CHECK_EVERY * 3)
check("and not again on its own", $messages.length == 1)
U.battled
frames.()
check("again after a battle", $messages.length == 2)
U.need = ['1.12.0', Time.now.to_i - 1]
frames.()
check("and once more as the hour runs out", $messages.length == 3 && $messages[2].include?("can't battle until"))
frames.(U::CHECK_EVERY * 3)
check("then only after battles", $messages.length == 3)
$version = '1.12.0'
U.battled
frames.()
check("an up-to-date connector says nothing", $messages.length == 3)
$version = '1.11.9'

# Reading it with the roster, and keeping it on disk.
fetched = 0
DraftHTTP.singleton_class.send(:define_method, :get) { |_url| fetched += 1; @answer }
link = { 'webhook' => 'https://discord.com/api/webhooks/1/x', 'code' => 'c', 'roster' => '555' }
DraftTracker.singleton_class.send(:define_method, :link) { link }
look = ->(now) { R.look(now); R.thread&.join }
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    R.roster_id = nil; R.bits = nil; R.next_read = 0; U.need = nil
    DraftHTTP.instance_variable_set(:@answer, roster_body('draft-roster v1 AA==', ['1.12.0', 7000]))
    look.(1000)
    check("read with the roster", U.need == ['1.12.0', 7000] && U.due)
    check("and kept on disk", File.read(U::CACHE_FILE) == "555 1.12.0 7000 #{U.sign(link, '555', '1.12.0', 7000)}\n")
    File.write(U::CACHE_FILE, File.read(U::CACHE_FILE).sub('7000', '9999999'))   # the requirement edited by hand
    R.roster_id = nil; U.need = nil
    DraftHTTP.instance_variable_set(:@answer, nil)
    look.(4000)
    check("an edited requirement is ignored", U.need.nil?)
    File.write(U::CACHE_FILE, "555 1.12.0 7000 #{U.sign(link, '555', '1.12.0', 7000)}\n")
    R.roster_id = nil; U.need = nil   # a restart, offline
    DraftHTTP.instance_variable_set(:@answer, nil)
    look.(5000)
    check("after a restart the saved requirement holds while offline", U.need == ['1.12.0', 7000])
    DraftHTTP.instance_variable_set(:@answer, roster_body('draft-roster v1 AA=='))
    R.next_read = 0
    look.(6000)
    check("a roster with no requirement any more lifts it", U.need.nil? && File.read(U::CACHE_FILE) == "")
    link = link.merge('roster' => '777')
    look.(6001)
    check("another link's roster starts with nothing", U.need.nil?)
  end
end
