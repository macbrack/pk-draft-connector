# A league's tournaments in the game (core/gifts.rb, and the link battle and party detail they lean on): prizes put
# in the save once, only from lines the link's code signs; the badge count a tournament waits at; a link battle read
# with both sides' personal ids; the party sent with who each Pokemon is and its set. On Reborn's build, the game
# with online battles (Scripts/Online/Battle_Online.rb).
require_relative 'support/reborn'
require 'json'
require 'openssl'

G = DraftGifts
LINK = { 'url' => 'https://bot.example', 'code' => 's3cret', 'trainer' => 'Aby' }.freeze
def sig(line, code = LINK['code']) = OpenSSL::HMAC.hexdigest('SHA256', code, line)
def signed(line, code = LINK['code']) = "#{line} #{sig(line, code)}"

# The engine's names the gifts use: items keyed by symbol ($cache.items), the bag, the item's name, the save's globals.
$cache = Struct.new(:items).new({ LIFEORB: :data, KINGSROCK: :data })
Bag = Struct.new(:got, :full) { def pbStoreItem(item, qty = 1) full ? false : (got << [item, qty]) && true end }
$PokemonBag = Bag.new([], false)
def getItemName(item) { LIFEORB: 'Life Orb', KINGSROCK: "King's Rock" }[item] end
$PokemonGlobal = Object.new
$Trainer = Struct.new(:name, :party, :id, :badges, :numbadges).new('Aby', [], 1, [true] * 3, 3)
$PokemonStorage = Struct.new(:boxes).new([])
$told = []
module Kernel; def self.pbMessage(t) $told << t end; end
DraftTracker.define_singleton_method(:link) { LINK }
DraftUpdate.define_singleton_method(:quiet?) { true }
DraftGame.define_singleton_method(:play_time) { 500 }
DraftRoster.roster_id = DraftRoster.key(LINK)
events = -> { (DraftWatch.ledger || {}).fetch('events', []).select { |e| %w[gift link].include?(e['k']) } }
look = -> { G.instance_variable_set(:@frames, G::CHECK_EVERY); G.tick }

body = [signed('draft-roster v1 AA=='), signed('draft-gift v1 ab12 LIFEORB'), 'draft-gift v1 cd34 KINGSROCK ' + '0' * 64,
        signed('draft-gift v1 ef56 MASTERBALL', 'another code'), signed('draft-hold v1 4')].join("\n")
G.read(LINK, body)
check("only the prizes the link's code signs are taken", G.offers == [%w[ab12 LIFEORB]], G.offers.inspect)
check("and the hold", G.hold == 4)
embed = %({"id":"555","content":"draft-roster v1 AA==","embeds":[{"description":"#{signed('draft-gift v1 ab12 LIFEORB')}"}]})
G.read(LINK, embed)
check("a roster message's embed carries a prize the same way", G.offers == [%w[ab12 LIFEORB]] && G.hold.nil?)

look.()
check("a prize goes in the bag once, and the player is told to save to keep it",
      $PokemonBag.got == [[:LIFEORB, 1]] && $told.last.include?('Life Orb') && $told.last.include?('Save'))
look.()
check("and never twice", $PokemonBag.got.length == 1)
check("the bot hears nothing until a save keeps it", events.().empty?)
G.saved
check("saving tells the bot it's in the save, with the game's name for it",
      events.().map { |e| e.slice('k', 'id', 'item') } == [{ 'k' => 'gift', 'id' => 'ab12', 'item' => 'Life Orb' }])
G.saved
check("once", events.().length == 1)
# a save loaded from before the prize: its record has no prize, so it's given again, as the bot still offers it
$PokemonGlobal.instance_variable_set(:@draft_gifts, {})
look.()
check("a save from before it gets the prize again", $PokemonBag.got.length == 2)

$PokemonGlobal.instance_variable_set(:@draft_gifts, {})
$PokemonBag.full = true
$told.clear
look.()
look.()
check("no room in the bag: nothing given, nothing recorded, the player told once",
      $PokemonBag.got.length == 2 && G.record.empty? && $told.length == 1 && $told[0].include?('make room'))
$PokemonBag.full = false

G.read(LINK, signed('draft-gift v1 zz99 GSBALL'))
look.()
check("an item the game doesn't have is said at once, so the trainer picks another",
      events.().last.slice('k', 'id', 'item', 'missing') == { 'k' => 'gift', 'id' => 'zz99', 'item' => 'GSBALL', 'missing' => true })
look.()
check("and said once", events.().count { |e| e['id'] == 'zz99' } == 1)

G.read(LINK, signed('draft-gift v1 kr01 KINGSROCK'))
DraftRoster.roster_id = 'another roster'
look.()
check("a prize read for another link waits", !G.record.key?('kr01'))
DraftRoster.roster_id = DraftRoster.key(LINK)

$told.clear
G.read(LINK, [signed('draft-roster v1 AA=='), signed('draft-hold v1 3')].join("\n"))
look.()
look.()
check("past the hold's badge count the player is told to wait for the tournament, once a launch",
      $told.count { |t| t.include?('starts at 3 badges') } == 1)

# The party, with who each Pokemon is and its set (Scripts/Pokemon.rb's fields).
class FakeMon
  attr_accessor :species, :form, :level, :dexnum, :item, :moves, :ability, :nature, :iv, :ev, :personalID, :ot, :trainerID, :exp
  def initialize(dex, species, pid, item = nil)
    @dexnum, @species, @form, @level, @personalID, @item = dex, species, 0, 50, pid, item
    @moves, @ability, @nature, @iv, @ev = [], nil, :TIMID, [31] * 6, [0] * 6
  end
  def isEgg?; false; end
  attr_accessor :hp, :status
  def name; @nickname || @species.to_s; end
  def nickname=(n) @nickname = n end
  def totalhp; 80; end
end
mon = FakeMon.new(25, :PIKACHU, 7, :LIFEORB)
check("a party Pokemon carries who it is and its set", DraftTracker.set_of(mon).slice('pid', 'item', 'nature', 'iv') ==
      { 'pid' => 7, 'item' => 'Life Orb', 'nature' => 'TIMID', 'iv' => [31] * 6 }, DraftTracker.set_of(mon).inspect)
json = DraftTracker.payload(LINK, [[[25, 'PIKACHU', 0, 50, 0, false, DraftTracker.set_of(mon)]], [], [], nil, false, [0, 0, 0]], nil)
party = JSON.parse(json)['party']
check("and the post sends it beside the usual fields", party[0]['d'] == 25 && party[0]['pid'] == 7 &&
      party[0]['item'] == 'Life Orb' && !party[0].key?('ability'), party.inspect)

# A stream overlay shows each party Pokemon's nickname, HP and status, and they change the post's fingerprint.
mon.nickname, mon.hp, mon.status = 'Sparky', 20, :PARALYSIS
shown = DraftTracker.shown(mon)
check("a party Pokemon's nickname, HP and status are sent for the overlay",
      shown == { 'n' => 'Sparky', 'hp' => 20, 'mhp' => 80, 'st' => 'PARALYSIS' }, shown.inspect)
mon.hp = 0
check("a fainted one has no status", DraftTracker.shown(mon) == { 'n' => 'Sparky', 'hp' => 0, 'mhp' => 80 })
plain = Object.new
check("a Pokemon that can't say sends nothing extra, and the post stays valid JSON",
      DraftTracker.shown(plain) == {} &&
      JSON.parse(DraftTracker.payload(LINK, [[[25, 'PIKACHU', 0, 50, 0, false, {}]], [], [], nil, false, [0, 0, 0]], nil))['party'][0] ==
        { 'd' => 25, 's' => 'PIKACHU', 'f' => 0, 'l' => 50 })
json = DraftTracker.payload(LINK, [[[25, 'PIKACHU', 0, 50, 0, false, DraftTracker.shown(mon).merge(DraftTracker.set_of(mon))]], [], [], nil, false, [0, 0, 0]], nil)
check("the post carries them beside the set", JSON.parse(json)['party'][0].values_at('n', 'hp', 'mhp', 'pid') == ['Sparky', 0, 80, 7])

# An online battle (Scripts/Online/Battle_Online.rb): its own pbStartBattle plays it out and answers the decision.
class PokeBattle_Battle
  def initialize(p1, p2, opponent) @party1, @party2, @opponent = p1, p2, opponent end
  def pbStartBattle(canlose = false) @decision = 0 end
end
class PokeBattle_OnlineBattle < PokeBattle_Battle
  def isOnline?; true; end
  def pbStartBattle(canlose = false)
    super
    @party1[0].item = nil   # a Focus Sash used up mid-battle
    @decision = 1
  end
end
DraftHook.install
foe = FakeMon.new(95, :ONIX, 11)
ash = Object.new.tap { |t| def t.fullname = 'Ash' }   # Scripts/Trainer.rb's PokeBattle_Trainer
battle = PokeBattle_OnlineBattle.new([mon], [foe], ash)
check("the online battle plays out as before", battle.pbStartBattle(true) == 1)
link = events.().find { |e| e['k'] == 'link' }
check("and is read: who it was against, the result, the team as it went in, the other side's ids",
      link && link['vs'] == 'Ash' && link['result'] == 'won' && link['team'][0]['pid'] == 7 &&
      link['team'][0]['item'] == 'Life Orb' && link['foe'] == [{ 'd' => 95, 's' => 'ONIX', 'f' => 0, 'l' => 50, 'pid' => 11 }],
      link.inspect)

# Reborn's online play (Scripts/Online/Connect&Register&Login&New.rb, class Connect) runs its own screen from the
# Pokegear: it saves first, then plays battles one after another without going back to the map, and the game can
# close from there (or the connection drop it). So a link battle is posted as soon as the player's party is back
# (restore_trainer_party), not at the next overworld look, and the screen keeps posting while the party is home.
$Trainer.party = [mon]
class << $Trainer; attr_accessor :storedOnlineParty; end
$Trainer.storedOnlineParty = []
class Connect
  def initialize(foe) @foe = foe end
  def update; end   # the screen's frame: $network.listen, the viewport, Graphics.update
  def backup_trainer_party
    $Trainer.storedOnlineParty = $Trainer.party.map(&:clone)
  end
  def restore_trainer_party
    return if $Trainer.storedOnlineParty == []
    $Trainer.party = $Trainer.storedOnlineParty
    $Trainer.storedOnlineParty = []
  end
  def start_battle(opponent)
    backup_trainer_party
    PokeBattle_OnlineBattle.new($Trainer.party, [@foe], opponent).pbStartBattle(true)
    restore_trainer_party
    $menu_posts = $posts.length   # "You won the battle." and the menu wait here for the player
  end
end
DraftHook.install
$posts = []
DraftTracker.define_singleton_method(:post) { |_link, mons, fp, *_| $posts << DraftWatch.payload[0]['events'].map { |e| e['k'] }; @sent = fp }
DraftTracker.sent = DraftTracker.pending = nil
DraftTracker.last_post = Time.now.to_i
DraftWatch.look(LINK, DraftGame.held)   # the map's looks before the Pokegear opened
DraftWatch.ledger['events'].clear
Connect.new(foe).start_battle(ash)
check("a link battle in Reborn's online screen is posted as the party comes back, before its menus",
      $menu_posts == 1 && $posts.last.include?('link'), $posts.inspect)
$Trainer.storedOnlineParty = [mon.clone]
DraftTracker.urgent = true
Connect.new(foe).update
check("the online screen leaves the party alone while it's lent to a battle", $posts.length == 1, $posts.inspect)
$Trainer.storedOnlineParty = []
DraftTracker.urgent = false
$Trainer.party[0].level = 51   # the party as start_battle gave it back
DraftTracker.last_post = Time.now.to_i - DraftTracker::RETRY_AFTER
2.times { DraftTracker.instance_variable_set(:@frames, DraftTracker::CHECK_EVERY); Connect.new(foe).update }   # changed, then held still
check("and looks as the map does once the party is home (a change, a post that failed)", $posts.length == 2, $posts.inspect)
