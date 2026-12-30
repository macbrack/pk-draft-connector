# Draft limits on a mod pack's settings (core/limits.rb): read from a roster line the link's code signs, kept on disk
# for its roster, given to the pack only while the linked save is played, and reported with each post (`watch.tools`),
# with Reborn Tools' settings in force (games/reborn/watch.rb).
require_relative 'support/reborn'
require 'openssl'

L = DraftLimits
LINK = { 'url' => 'https://bot.example', 'code' => 's3cret', 'trainer' => 'Aby' }.freeze
def signed(line, code = LINK['code']) = "#{line} #{OpenSSL::HMAC.hexdigest('SHA256', code, line)}"
ROSTER = DraftRoster::PREFIX + ['A'].pack('m0')

DraftTracker.define_singleton_method(:link) { LINK }
DraftRoster.roster_id = DraftRoster.key(LINK)

L.read(LINK, [ROSTER, 'draft-limits v1 reborn-tools candy=20 ' + '0' * 64,
              signed('draft-limits v1 reborn-tools gun=off', 'another code')].join("\n"))
check("a line the link's code doesn't sign is no line", L.for('reborn-tools') == {})
L.read(LINK, [ROSTER, signed('draft-limits v1 reborn-tools candy=20,gun=off,power_items=64')].join("\n"))
check("a signed line gives the pack its limits: off as false, amounts as numbers",
      L.for('reborn-tools') == { 'candy' => 20, 'gun' => false, 'power_items' => 64 }, L.for('reborn-tools').inspect)
check("another pack has none", L.for('other-pack') == {})
embed = %({"id":"5","content":"#{ROSTER}","embeds":[{"description":"#{signed('draft-limits v1 reborn-tools candy=5')}"}]})
L.read(LINK, embed)
check("and as a roster message's embed", L.for('reborn-tools') == { 'candy' => 5 })
L.read(LINK, [ROSTER, signed('draft-limits v1 reborn-tools candy=5'), signed('draft-limits v1 other-pack x=off')].join("\n"))
check("a line per pack", L.for('reborn-tools') == { 'candy' => 5 } && L.for('other-pack') == { 'x' => false })

DraftRoster.roster_id = 'another roster'
check("limits read for another link hold nothing in this save", L.for('reborn-tools') == {})
DraftRoster.roster_id = nil
check("nor with no link (the title screen, an unlinked save)", L.for('reborn-tools') == {})
DraftRoster.roster_id = DraftRoster.key(LINK)

# Kept on disk with its roster: a game started again offline still holds them
L.read(LINK, [ROSTER, signed('draft-limits v1 reborn-tools candy=10,gun=off')].join("\n"))
L.instance_variable_set(:@limits, {})
L.load(LINK)
check("a game started again with no network holds the limits from disk", L.for('reborn-tools') == { 'candy' => 10, 'gun' => false })
check("only for its own link", (L.load(LINK.merge('code' => 'new code', 'url' => 'https://bot.example/x')); L.for('reborn-tools') == {}))
File.write(L::CACHE_FILE, File.read(L::CACHE_FILE).sub('candy=10', 'candy=100'))
L.load(LINK)
check("a line edited on disk is no line", L.for('reborn-tools') == {}, L.for('reborn-tools').inspect)
L.read(LINK, ROSTER)
L.load(LINK)
check("a roster without the line drops the kept one (the draft lifted its limits)", L.for('reborn-tools') == {})
check("and nothing is kept on disk for it", L.cached.fetch(DraftRoster.key(LINK), []).empty?)

# The report: nothing without the pack
check("a game without Reborn Tools reports no packs", L.report == {})
module CandyMultiplier
  def self.multiplier = 20
end
check("the Candy Multiplier without the pack's core still multiplies, so it's reported as keeping to no limit",
      L.report == { 'reborn-tools' => { 'follows' => false, 'set' => { 'candy' => 20 }, 'limits' => {} } }, L.report.inspect)

# Reborn Tools' settings, as its core keeps them (patch/Mods/zzzz_0_reborn_tools.rb)
module RebornSettings
  Setting = Struct.new(:tag)
  @values = { candy: 20, gun: true, breeder: false, odd: 'text' }
  def self.list = @values.keys.map { |t| Setting.new(t) }
  def self.value(tag) = @values[tag]
  def self.limit(_tag) = nil
end
module RebornTools
  VERSION = '1.18.0'
end
L.read(LINK, [ROSTER, signed('draft-limits v1 reborn-tools candy=20,breeder=off')].join("\n"))
report = L.report
check("the post carries Reborn Tools' settings in force, the version, that it keeps to limits and the limits held",
      report == { 'reborn-tools' => { 'version' => '1.18.0', 'follows' => true,
                                      'set' => { 'candy' => 20, 'gun' => true, 'breeder' => false },
                                      'limits' => { 'candy' => 20, 'breeder' => 'off' } } }, report.inspect)
module RebornSettings
  def self.reported(tag) = tag == :odd ? 1 : value(tag)
end
check("a pack that reports a named value by its worth is read that way (Candy Sell Value's Scaled as 1)",
      L.report['reborn-tools']['set'] == { 'candy' => 20, 'gun' => true, 'breeder' => false, 'odd' => 1 },
      L.report.inspect)
RebornSettings.singleton_class.send(:remove_method, :reported)
RebornSettings.singleton_class.send(:remove_method, :limit)
check("an older pack doesn't keep to limits", L.report['reborn-tools']['follows'] == false)
payload = DraftWatch.payload[0]
check("the watch object carries it as `tools`", payload['tools'] == L.report, payload['tools'].inspect)
$PokemonGlobal = Object.new
DraftWatch.ledger!
before = DraftWatch.fingerprint
RebornSettings.instance_variable_get(:@values)[:candy] = 50
check("a setting changing changes the post's fingerprint, so it's sent", DraftWatch.fingerprint != before)
RebornSettings.define_singleton_method(:list) { raise 'broken' }
check("a pack that fails reports nothing rather than stopping the post", L.report == {})

