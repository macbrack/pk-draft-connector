# The death tally (core/deaths.rb, hooked on the battle in core/watch.rb): party wipes and battles reset or quit in,
# kept per playthrough beside the game and sent on the trainer card.
require_relative 'support/rejuvenation'
require 'json'
require 'tmpdir'

Mon = Struct.new(:dexnum, :species, :form, :level, :egg) { def isEgg?; egg; end }
$Trainer = Struct.new(:name, :numbadges, :party, :id, :badges).new('Aby', 3, [Mon.new(1, :BULBASAUR, 0, 12, false)], 111)
$PokemonStorage = Struct.new(:boxes).new([])
$game_switches = {}

Foe = Struct.new(:name) { def fullname; "Gym Leader #{name}"; end }
class PokeBattle_Battle
  def initialize(online = false, outcome = 1, trainer = false) @online, @outcome, @opponent = online, outcome, (trainer ? Foe.new('Joey') : nil) end
  def isOnline?; @online; end
  def pbStartBattle(canlose = false)
    yield if block_given?
    @decision = @outcome
  end
end
DraftHook.install

D = DraftDeaths
fight = ->(outcome = 1, online = false, trainer = false, &blk) { PokeBattle_Battle.new(online, outcome, trainer).pbStartBattle(&blk) }
file = -> { File.exist?(D::FILE) ? File.read(D::FILE) : nil }

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    check("a playthrough starts clean", D.counts == [0, 0, 0])
    fight.(1)
    check("a won battle counts nothing and leaves no marker", D.counts == [0, 0, 0] && !File.exist?(D::MARKER))
    fight.(2)
    check("a lost battle is a party wipe, written beside the game", D.counts == [1, 0, 0] && file.() == "111 1 0 0\n", file.().inspect)
    fight.(2, true)
    check("a link battle against another player's game counts nothing", D.counts == [1, 0, 0])
    $game_switches[:NotPlayerCharacter] = true
    fight.(2)
    $game_switches[:NotPlayerCharacter] = false
    check("nor does one fought as another character", D.counts == [1, 0, 0])

    fight.(1) { check("a battle under way leaves a marker with the trainer ID", File.read(D::MARKER) == '111 w') }
    D.settle
    check("settling during a battle counts nothing", D.counts == [1, 0, 0])

    # a reset unwinds through the battle as an exception: the marker stays, and the next look counts it once
    begin
      fight.(1, false, true) { raise Interrupt, 'reset' }
    rescue Interrupt
      nil
    end
    check("a reset in a trainer battle leaves its marker", File.read(D::MARKER) == '111 t')
    D.instance_variable_set(:@open, false)   # the reset ran every script again
    D.settle
    D.settle
    check("and the next look counts it once", D.counts == [1, 1, 0] && !File.exist?(D::MARKER) && file.() == "111 1 1 0\n")

    File.write(D::MARKER, '111 t')
    fight.(1)
    check("a battle left open by a closed game is counted when the next one starts", D.counts == [1, 2, 0])
    begin
      fight.(1) { raise Interrupt, 'reset' }   # a wild encounter, say a shiny hunt
    rescue Interrupt
      nil
    end
    D.instance_variable_set(:@open, false)
    D.settle
    check("a reset in a wild encounter is counted apart", D.counts == [1, 2, 1] && file.() == "111 1 2 1\n", file.().inspect)
    File.write(D::MARKER, '111')   # a marker from before the split: a trainer battle's
    D.settle
    check("a marker from before the split counts as a battle reset", D.counts == [1, 3, 1])

    D.instance_variable_set(:@kept, {})
    check("the tally is read back from the file", D.counts == [1, 3, 1])
    check("another playthrough has its own", D.counts(222) == [0, 0, 0])
    File.write(D::FILE, "111 1 2\n333 4 5 6\nnot a line\n")
    D.instance_variable_set(:@kept, {})
    fight.(2)
    check("others' lines are kept, a damaged line is dropped", file.() == "111 2 2 0\n333 4 5 6\n", file.().inspect)

    # the card
    mons = DraftTracker.collect
    check("the tracker carries the tally", mons[5] == [2, 2, 0], mons.inspect)
    card = DraftTracker.card(mons)
    check("and the card sends it", card.values_at('wipes', 'resets', 'wild_resets') == [2, 2, 0], card.inspect)
    check("in the post", JSON.parse(DraftTracker.payload({ 'code' => 'c', 'trainer' => 'Aby' }, mons, {}))['card'].values_at('wipes', 'resets', 'wild_resets') == [2, 2, 0])

    # never into the game: a folder that can't be written keeps the tally for the launch
    D.instance_variable_set(:@kept, {})
    File.delete(D::FILE)
    Dir.mkdir(D::FILE)   # a directory where the file goes: writing fails
    fight.(2)
    check("a tally that can't be written is kept for the session", D.counts == [1, 0, 0])
  end
end
check("a post names the bot's address it follows, valid JSON either way",
      JSON.parse(DraftTracker.payload({ 'code' => 'c', 'url' => 'https://bot.example/sync' }, DraftTracker.collect, {}))['address'] == 'https://bot.example/sync' &&
        !JSON.parse(DraftTracker.payload({ 'code' => 'c', 'trainer' => 'Aby' }, DraftTracker.collect, {})).key?('address'))
