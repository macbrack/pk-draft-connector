# Draft tracker (core/tracker.rb, with Rejuvenation's DraftGame): sends the party and boxes to the draft bot's
# webhook once a change holds still, never while playing as another character, and retries a failed post a minute later.
require_relative 'support/rejuvenation'
require 'json'
require 'tmpdir'
require 'zlib'

# The base game's Pokemon (Scripts/Pokemon.rb: species, form, level, dexnum, isEgg?), trainer and storage.
Mon = Struct.new(:dexnum, :species, :form, :level, :egg) { def isEgg?; egg; end }
Box = Struct.new(:pokemon)
$Trainer = Struct.new(:name, :numbadges, :party, :id, :badges).new("Aby \"Ace\"", 3, [Mon.new(1, :BULBASAUR, 0, 12, false), nil,
                                                                           Mon.new(0, :EGG, 0, 1, true)], 111)
$PokemonStorage = Struct.new(:boxes).new([Box.new([nil, Mon.new(19, :RATTATA, 1, 4, false)]), Box.new([nil])])
$game_switches = {}

T = DraftTracker
# The claims on disk without their signatures: "<code> <trainer ID>" lines.
def claims_file = File.read(T::CLAIMS_FILE).lines.map { |l| l.split.first(2).join(' ') + "\n" }.join

LINK = 'draft_link.json'   # the name every link file had before the bot named them per trainer
posts = []
DraftHTTP.client = :net_http   # Rejuvenation ships net/http: the gzipped file
DraftHTTP.singleton_class.send(:define_method, :post_file) { |url, note, body, name, type| posts << [url, body, name, note]; @ok }
def DraftHTTP.ok=(v) @ok = v end
DraftHTTP.ok = true
look = ->(now) { T.look(now); T.thread&.join }

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    look.(1000); look.(1003)
    check("no link file, no post", posts.empty?)

    File.write(LINK, '{"webhook": "https://discord.com/api/webhooks/1/x", "trainer": "Aby", "code": "c0de"}')
    look.(1004); look.(1005)
    check("a new link file waits for the player to save", posts.empty? && !File.exist?(T::CLAIMS_FILE))
    told = []
    Kernel.define_singleton_method(:pbMessage) { |t| told << t }
    $game_temp = Struct.new(:message_window_showing).new(false)
    $game_player = Struct.new(:moving) { def moving?; moving; end }.new(false)
    T.tell_unclaimed
    T.tell_unclaimed
    check("a link nobody has claimed is announced once, telling the player to save", told.length == 1 && told[0].include?("Save the game"))
    $game_player.moving = true
    File.write('draft_link-other.json', '{"webhook": "https://discord.com/api/webhooks/1/x", "trainer": "Other", "code": "0ther"}')
    T.tell_unclaimed
    check("not while the player is walking", told.length == 1)
    $game_player.moving = false
    T.tell_unclaimed
    check("another unclaimed link is announced too", told.length == 2)
    File.delete('draft_link-other.json')
    roster_looks = 0
    DraftRoster.singleton_class.send(:define_method, :look) { |*a| roster_looks += 1 }
    T.saved
    check("saving claims it for the playthrough saved", claims_file == "c0de 111\n")
    good_claims = File.read(T::CLAIMS_FILE)
    File.write(T::CLAIMS_FILE, good_claims.sub('111', '222'))
    check("a claim edited by hand holds nothing", T.read_claims(T.links).empty?)
    File.write(T::CLAIMS_FILE, "c0de 111\n")
    check("a claims file from before signing is taken once, so nobody links again", T.read_claims(T.links) == { 'c0de' => 111 })
    check("and written back signed", File.read(T::CLAIMS_FILE).split.length == 3 && T.read_claims(T.links) == { 'c0de' => 111 })
    File.write(T::CLAIMS_FILE, good_claims)
    check("and reads its roster at once, so the marks are there", roster_looks == 1)
    T.thread&.join
    check("and the save is posted at once, to the link's webhook",
          posts.length == 1 && posts[0][0] == "https://discord.com/api/webhooks/1/x")
    url, body, name, note = posts[0]
    data = JSON.parse(Zlib.gunzip(body))
    check("gzipped JSON with the link code and trainer", name == "pc.json.gz" && data["v"] == 1 &&
           data["code"] == "c0de" && data["name"] == "Aby \"Ace\"" && data["badges"] == 3)
    check("party and boxes, eggs left out", data["party"] == [{ "d" => 1, "s" => "BULBASAUR", "f" => 0, "l" => 12 }] &&
           data["boxes"] == [{ "d" => 19, "s" => "RATTATA", "f" => 1, "l" => 4, "b" => 0, "p" => 1 }], data.inspect)
    check("each box by its place in the PC, its name (the game's, else Box n) and size, for a stream's box widget",
          data["pc"] == [{ "i" => 0, "name" => "Box 1", "size" => 2 }, { "i" => 1, "name" => "Box 2", "size" => 1 }], data.inspect)
    check("a readable note", note == "Aby: 1 in the party, 1 in the boxes")

    look.(1030); look.(1033)
    check("nothing changed, nothing sent", posts.length == 1)

    $Trainer.party[0].level = 13
    look.(1040)
    check("a change waits one more look to hold still", posts.length == 1)
    look.(1043)
    check("then a level up is sent", posts.length == 2 && JSON.parse(Zlib.gunzip(posts[1][1]))["party"][0]["l"] == 13)
    $Trainer.party[0].level = 14
    look.(1048); look.(1051)
    check("a change waits the minimum gap after the last post", posts.length == 2)

    $game_switches[:NotPlayerCharacter] = true
    $Trainer.party << Mon.new(25, :PIKACHU, 0, 30, false)
    look.(1100); look.(1103)
    check("nothing while playing as another character", posts.length == 2)
    $game_switches[:NotPlayerCharacter] = false

    DraftHTTP.ok = false
    look.(1110); look.(1113)
    check("a failed post is tried", posts.length == 3)
    look.(1130); look.(1150)
    check("and not again within a minute", posts.length == 3)
    DraftHTTP.ok = true
    look.(1174)
    check("then retried with what the boxes hold", posts.length == 4 && JSON.parse(Zlib.gunzip(posts[3][1]))["party"].length == 2)
    look.(1200); look.(1203)
    check("and once taken, not sent again", posts.length == 4)

    File.write(LINK, '{"webhook": "https://discord.com/api/webhooks/2/y", "trainer": "Aby", "code": "n3w"}')
    File.utime(Time.now, Time.now + 5, LINK)   # a newer file, even within the same second
    look.(1300); look.(1303)
    check("a new /gamelink waits for a save too", posts.length == 4)
    T.saved
    look.(1310); look.(1313)
    check("then takes over without a restart", posts.length == 5 && posts[4][0].include?("/2/y") &&
           JSON.parse(Zlib.gunzip(posts[4][1]))["code"] == "n3w")
    File.delete(LINK)
    $Trainer.party[0].level = 14
    look.(1400); look.(1403)
    check("a removed link file stops sending", posts.length == 5)

    # One link per playthrough (its trainer ID): the first playthrough saved after a link file arrives claims it.
    link_file = ->(file, hook, code, age, trainer = 'Aby') do
      File.write(file, %({"webhook": "https://discord.com/api/webhooks/#{hook}", "trainer": "#{trainer}", "code": "#{code}"}))
      File.utime(Time.now, Time.now + age, file)
    end
    sends = ->(now) { n = posts.length; look.(now); look.(now + 3); posts[n..].map { |p| JSON.parse(Zlib.gunzip(p[1]))["code"] } }
    link_file.('draft_link-Aby.json', '3/z', 'run1', 10)
    $Trainer.party[0].level = 15
    $Trainer.id = 222   # another save in the same folder, another playthrough: loaded, looked at, never saved
    check("loading a save without saving sends nothing", sends.(1450) == [] && T.link.nil?)
    $Trainer.id = 111
    T.saved
    check("a link file named for its trainer works too", sends.(1500) == ['run1'])
    check("and the playthrough saved claims it", claims_file == "run1 111\n")
    T.saved
    check("saving again changes nothing", claims_file == "run1 111\n")
    $Trainer.id = 222
    $Trainer.party[0].level = 16
    T.saved
    check("another playthrough's save sends nothing, even saved", sends.(1600) == [] && T.link.nil?)
    link_file.('draft_link-Duckie.json', '4/w', 'run2', 20, 'Duckie')   # a second player on this PC
    check("a second link file waits for a save", sends.(1650) == [])
    T.saved
    check("and is claimed by the playthrough saved next", sends.(1700) == ['run2'] &&
           claims_file.lines.sort == ["run1 111\n", "run2 222\n"])
    $Trainer.id = 111
    check("each save sends with its own link", sends.(1800) == ['run1'])
    $Trainer.id = 333
    $Trainer.party[0].level = 17
    check("a third playthrough sends nothing", sends.(1900) == [])
    link_file.('draft_link-Aby.json', '3/z', 'run1b', 30)   # a new /gamelink: a new code, free to claim again
    T.saved
    check("a new /gamelink moves the link to the playthrough saved next", sends.(2000) == ['run1b'] &&
           claims_file.lines.sort == ["run1b 333\n", "run2 222\n"])
    $Trainer.id = 111
    $Trainer.party[0].level = 18
    check("and the old playthrough no longer sends", sends.(2100) == [])
    T.instance_variable_set(:@link_stamp, nil)   # a restart: the claims come back from the file
    T.instance_variable_set(:@session_claims, {})
    $Trainer.id = 222
    check("claims last across restarts", T.link && T.link['code'] == 'run2')
    $game_switches[:NotPlayerCharacter] = true   # a character switch: the player's own ID is in PlayerDataBackup
    $Trainer.id = 999
    $game_variables = { PlayerDataBackup: [[], 0, 0, 222] }
    check("while playing as another character the link stays the player's", T.link && T.link['code'] == 'run2')
    $game_switches[:NotPlayerCharacter] = false

    # Upgrading: the save claimed the old draft_link.json, then a new /gamelink arrives under the new name.
    Dir.glob('draft_link*.json').each { |f| File.delete(f) }
    File.delete(T::CLAIMS_FILE)
    $Trainer.id = 111
    link_file.(LINK, '5/v', 'old', 40)
    T.saved
    check("an upgraded single save claims its old draft_link.json", T.link && T.link['code'] == 'old')
    link_file.('draft_link-aby.json', '5/v', 'new', 50)
    T.saved
    check("a newer link for the same trainer replaces it, whatever its name", T.link && T.link['code'] == 'new' &&
           claims_file == "new 111\n")
    File.write('draft_link-aby (1).json', %({"webhook": "https://discord.com/api/webhooks/5/v", "trainer": "Aby", ) +
               %("code": "newer", "draft": "live"}))
    File.utime(Time.now, Time.now + 60, 'draft_link-aby (1).json')
    T.saved
    check("a browser's renamed copy counts as the newest", T.link && T.link['code'] == 'newer')
    File.binwrite('draft_link-junk.json', "\xFF\xFE\"\x00w\x00\x80\x81".b)
    File.utime(Time.now, Time.now + 70, 'draft_link-junk.json')
    check("a file that isn't text is skipped, never a fault", T.link && T.link['code'] == 'newer')
    File.binwrite(T::CLAIMS_FILE, "\xFF\xFE\x80".b)
    T.instance_variable_set(:@link_stamp, nil)
    check("an unreadable claims file is no fault: this session's claim holds", T.link && T.link['code'] == 'newer')
    T.instance_variable_set(:@session_claims, {})   # a restart
    T.instance_variable_set(:@link_stamp, nil)
    check("after a restart the link waits for a save again", T.link.nil?)
    T.saved
    check("and the next save claims it afresh", T.link && T.link['code'] == 'newer')

    # A save that already holds a link moves to a newer one from another draft (the player relinked into a new test
    # draft), but never to another trainer's link in its own draft (two players on one PC).
    drafted = ->(file, trainer, draft, code, age) do
      File.write(file, %({"webhook": "https://discord.com/api/webhooks/6/u", "trainer": "#{trainer}", ) +
                       %("draft": "#{draft}", "code": "#{code}"}))
      File.utime(Time.now, Time.now + age, file)
    end
    drafted.('draft_link-duckie.json', 'Duckie', 'live', 'duckie-live', 80)
    T.saved
    check("another trainer's newer link in the same draft isn't taken by a save that has one",
          T.link && T.link['code'] == 'newer')
    drafted.('draft_link-aby-test2.json', 'Aby', 'test2', 'aby-test2', 90)
    T.saved
    check("a newer link from another draft moves the save to it", T.link && T.link['code'] == 'aby-test2' &&
           claims_file.lines.sort == ["aby-test2 111\n", "newer 111\n"])
    $Trainer.id = 222
    T.saved
    check("and its old link stays its own: another save takes only what's free", T.link &&
           T.link['code'] == 'duckie-live')
    $Trainer.id = 111
    T.instance_variable_set(:@session_claims, {})   # a restart
    T.instance_variable_set(:@link_stamp, nil)
    check("after a restart the save keeps the newest link it holds", T.link && T.link['code'] == 'aby-test2')
  end
end

# A launch with a link already claimed: the first look posts at once, without waiting to hold still.
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    File.write(LINK, '{"webhook": "https://discord.com/api/webhooks/1/x", "trainer": "Aby", "code": "l4unch"}')
    T.saved
    T.thread&.join
    before = posts.length
    T.sent = nil; T.pending = nil   # the game launched again with the same link
    look.(5000)
    check("a launch's first look posts at once", posts.length == before + 1)
    look.(5020)
    check("and the next look sends nothing more", posts.length == before + 1)
  end
end

# A game folder the player can't write to (draft_claims.txt fails): the claim a save takes holds for the session.
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    T.instance_variable_set(:@link_stamp, nil)
    T.instance_variable_set(:@session_claims, {})
    T.singleton_class.send(:alias_method, :__write_claims, :write_claims)
    T.define_singleton_method(:write_claims) { |*| nil }   # what a failed write leaves: no file
    File.write(LINK, '{"webhook": "https://discord.com/api/webhooks/7/t", "trainer": "Aby", "code": "ro"}')
    $Trainer.party[0].level = 19
    T.saved
    n = posts.length
    look.(4000); look.(4003)
    check("a read-only folder still sends once saved", !File.exist?(T::CLAIMS_FILE) && posts.length == n + 1 &&
           JSON.parse(Zlib.gunzip(posts[-1][1]))["code"] == "ro")
    $Trainer.id = 222
    check("and only for the playthrough saved", T.link.nil?)
    $Trainer.id = 111
    T.singleton_class.send(:alias_method, :write_claims, :__write_claims)
  end
end

# The trainer card (Scripts/TrainerCard.rb) rides along: badges earned, ID, money, Pokedex, play time, sprite.
$Trainer.badges = [true, true, true, false, true]
$Trainer.numbadges = 4
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    T.instance_variable_set(:@link_stamp, nil)
    File.write(LINK, '{"webhook": "https://discord.com/api/webhooks/6/u", "trainer": "Aby", "code": "card"}')
    T.saved
    n = posts.length
    look.(5000); look.(5003)
    check("the card's badges are sent", posts.length == n + 1 &&
           JSON.parse(Zlib.gunzip(posts[-1][1]))["card"]["badges"] == [0, 1, 2, 4], posts[-1] && Zlib.gunzip(posts[-1][1]))
    $Trainer.badges[3] = true
    $Trainer.numbadges = 5
    look.(5100); look.(5103)
    check("a new badge alone is sent", posts.length == n + 2 &&
           JSON.parse(Zlib.gunzip(posts[-1][1])).values_at("badges", "card").then { |b, c| b == 5 && c["badges"] == [0, 1, 2, 3, 4] })

    # The rest of the card, with the engine's pieces (Trainer, Pokedex, Graphics' play clock, the sprite lookup).
    File.binwrite('trainer000_0.png', "\x89PNG fake".b)
    Dex = Struct.new(:getOwnedCount, :getSeenCount)
    $Trainer.define_singleton_method(:publicID) { |id| id % 65536 }
    $Trainer.define_singleton_method(:money) { 12_345 }
    $Trainer.define_singleton_method(:pokedex) { Dex.new(40, 90) }
    $Trainer.define_singleton_method(:trainertype) { :PROTAG }
    Object.send(:define_method, :pbPlayerSpriteFile) { |type| type == :PROTAG ? 'trainer000_0' : nil }
    Object.send(:define_method, :pbResolveBitmap) { |f| File.exist?("#{f}.png") ? "#{f}.png" : nil }
    Object.send(:private, :pbPlayerSpriteFile, :pbResolveBitmap)
    $game_variables = { V13Story: 11 }
    clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Object.const_set(:Graphics, Module.new)
    Graphics.define_singleton_method(:time_passed) { 3600 * 40 }
    Graphics.define_singleton_method(:start_playing) { clock - 120 }
    look.(5200); look.(5203)
    card = posts.length == n + 3 && JSON.parse(Zlib.gunzip(posts[-1][1]))["card"]
    check("a new sprite is sent, with the whole card", card && card.values_at("id", "money", "owned", "seen", "badge_art") ==
           [111, 12_345, 40, 90, 1] && card["sprite"].unpack1('m0') == "\x89PNG fake".b && (3720..3725).cover?(card["time"]),
           card.to_s)
    look.(5300); look.(5303)
    check("money and play time alone start no post", posts.length == n + 3)
    File.binwrite('trainer000_0.gif', "GIF89a fake".b)   # pbResolveBitmap prefers a .gif of the same name
    Object.send(:define_method, :pbResolveBitmap) { |f| File.exist?("#{f}.gif") ? "#{f}.gif" : nil }
    look.(5400); look.(5403)
    card = posts.length == n + 4 && JSON.parse(Zlib.gunzip(posts[-1][1]))["card"]
    check("a sprite that isn't a PNG is left out, and the card still goes", card && !card.key?("sprite") &&
           card["badges"] == [0, 1, 2, 3, 4], card.to_s)
    check("no champion mark before the Champion is beaten", !card.key?("champion"))
    $PokemonGlobal = Struct.new(:hallOfFameLastNumber, :draft_checks_hidden, :draft_marks_style).new(1)
    look.(5500); look.(5503)
    card = posts.length == n + 5 && JSON.parse(Zlib.gunzip(posts[-1][1]))["card"]
    check("beating the Champion (a Hall of Fame entry) is sent on its own, as true", card && card["champion"] == true,
          card.to_s)
    look.(5600); look.(5603)
    check("and only once", posts.length == n + 5)

    $Trainer.party[0].level = 60
    T.urgent = true
    look.(5604)
    check("something urgent is posted on the first look, inside the minimum gap", posts.length == n + 6 &&
          JSON.parse(Zlib.gunzip(posts[-1][1]))["party"][0]["l"] == 60)
    T.urgent = true
    look.(5605)
    check("and with nothing new, nothing is sent, and it's done with", posts.length == n + 6 && !T.urgent)
  end
end

# The overworld drives it: Scene_Map#update still runs, and every CHECK_EVERY frames it looks.
looks = 0
T.singleton_class.send(:alias_method, :__look, :look)
T.singleton_class.send(:define_method, :look) { |*a| looks += 1 }
class Scene_Map; def update; @ran = (@ran || 0) + 1; end; attr_reader :ran; end
DraftHook.install
scene = Scene_Map.new
(T::CHECK_EVERY * 2).times { scene.update }
check("Scene_Map#update runs and looks every #{T::CHECK_EVERY} frames", scene.ran == T::CHECK_EVERY * 2 && looks == 2)
T.urgent = true
scene.update
check("something urgent is looked at on the next frame", looks == 3)
T.urgent = false
T.singleton_class.send(:define_method, :look) { |*a| looks += 1; raise NoMethodError, "broken" }
(T::CHECK_EVERY * 3).times { scene.update }
check("a tracker fault switches it off instead of stopping the game", T.off && looks == 4 && scene.ran == T::CHECK_EVERY * 5 + 1)


# Saving claims the link (Scripts/SaveLoad.rb: the top-level pbSave, true once the file is written).
def pbSave(safesave = false) $save_works end
DraftHook.install
check_save_claims("A Rejuvenation save") { |works| $save_works = works; pbSave }

# An F12 reset loads the connector again in the same Ruby (mkxp-z runs every script again): the playthrough keeps
# its link, read from the same files, and a claim held only in memory (a folder it can't write) is this session's.
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    File.write('draft_link-aby.json', '{"webhook": "https://discord.com/api/webhooks/1/x", "trainer": "Aby", "code": "f12"}')
    T.define_singleton_method(:write_claims) { |*| nil }   # a read-only folder
    T.saved
    check("before the reset the save holds the link", T.link && T.link['code'] == 'f12')
    draft_test_load_script(REJUV_SCRIPT)
    T.define_singleton_method(:write_claims) { |*| nil }
    check("after an F12 reset the same playthrough still has it", T.link && T.link['code'] == 'f12')
  end
end

# Rejuvenation's relearner teaches egg moves once the player holds HM02 (Scripts/MoveRelearner.rb).
$PokemonBag = Struct.new(:items) { def pbHasItem?(i) items.include?(i) end }.new([])
check("Rejuvenation: no egg moves at the relearner before HM02", !DraftGame.learnable.key?('eggs'))
$PokemonBag.items << :HM02
check("and egg moves once the player holds it", DraftGame.learnable['eggs'] == true)
