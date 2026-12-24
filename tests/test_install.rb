# Updating from the title menu (core/install.rb, games/rebornverse/install.rb): the offer a roster message carries,
# the signed package and everything that must refuse it, the install itself, and the menu entry in both Rebornverse
# games' title screens. Shown on Reborn's build; Rejuvenation's title screen (its ids list) at the end.
require_relative 'support/reborn'
require 'openssl'

I = DraftInstall
KEY = OpenSSL::PKey::RSA.new(2048)
OTHER_KEY = OpenSSL::PKey::RSA.new(2048)
I.send(:remove_const, :KEY_N)
I.const_set(:KEY_N, KEY.n.to_i)

$version = '1.15.0'
DraftGame.define_singleton_method(:connector_version) { $version }

def offer_body(version, id, extra = '')
  %({"id":"555","content":"draft-roster v1 AA==","embeds":[{"type":"rich","description":"draft-update v1 1.16.0 9"},) +
    %({"type":"rich","description":"#{I::PREFIX}#{version} #{id}"}]#{extra}})
end

# A package as the release builds it (tools/build.rb `package`), from a folder of files.
def make_package(files, game: 'reborn', version: '1.16.0', key: KEY)
  Dir.mktmpdir do |tmp|
    dir = File.join(tmp, 'a', 'b')   # deep enough that a path climbing out still lands in this temporary folder
    files.each do |path, bytes|
      FileUtils.mkdir_p(File.join(dir, File.dirname(path)))
      File.binwrite(File.join(dir, path), bytes)
    end
    package(dir, game, version, key)
  end
end

SCRIPT = "# new connector\nputs 1\n"
PNG = "\x89PNG\r\n\x1a\n\x00\xff binary".b
FILES = { 'patch/Mods/zzzz_draft_connector.rb' => SCRIPT, 'patch/Graphics/Pictures/Draft/check.png' => PNG }

Dir.mktmpdir do |folder|
  Dir.chdir(folder) do
    # The offer
    check("the offer is read from the roster message's embeds, beside the requirement",
          I.parse(offer_body('1.16.0', '777')) == ['1.16.0', '777'])
    check("a message without one offers nothing", I.parse('{"embeds":[]}').nil?)
    I.read(offer_body('1.16.0', '777'), 'code1')
    check("an offer read is kept for the next session", I.cached == ['1.16.0', '777', 'code1'])
    I.offer = nil
    check("the title menu offers a newer connector from what was kept", I.available == '1.16.0')
    I.read('{"embeds":[]}', 'code1')
    check("a roster without an offer leaves the last one", I.available == '1.16.0')
    $version = '1.16.0'
    check("nothing is offered once this connector is as new", I.available.nil?)
    $version = 'test'
    check("nor to a build without a release version", I.available.nil?)
    $version = '1.15.0'

    # SHA-256 without a library, for an engine that has none
    ok = [0, 1, 55, 56, 63, 64, 65, 1000].all? do |n|
      s = Random.new(n).bytes(n)
      I::Sha256.digest(s) == OpenSSL::Digest::SHA256.digest(s)
    end
    check("Ruby's own SHA-256 matches OpenSSL's", ok)

    # The package
    good = make_package(FILES)
    files = I.unpack(good)
    check("a package signed by the release unpacks to its files",
          files == FILES.to_a.sort_by(&:first) && I.instance_variable_get(:@installed) == '1.16.0', files.inspect[0, 200])
    check("one signed by any other key is refused", I.unpack(make_package(FILES, key: OTHER_KEY)) == :bad)
    check("one for another game is refused", I.unpack(make_package(FILES, game: 'rejuvenation')) == :other_game)
    check("one no newer than this connector is refused", I.unpack(make_package(FILES, version: '1.15.0')) == :not_newer)
    tampered = good.sub(Regexp.new("^data #{Regexp.escape([SCRIPT].pack('m0'))}$"), "data #{['# evil'].pack('m0')}")
    check("a file changed after signing is refused", tampered != good && I.unpack(tampered) == :bad)
    head_changed = good.sub('version 1.16.0', 'version 1.17.0')
    check("a header changed after signing is refused", I.unpack(head_changed) == :bad)
    check("one missing a file is refused", I.unpack(good.sub(/^data .*\n\z/, '')) == :bad)
    check("text that isn't a package is refused", I.unpack('<html>nope</html>') == :bad && I.unpack(nil) == :bad)
    check("a file outside the game folder is refused, even signed",
          I.unpack(make_package({ '../evil.rb' => 'x' })) == :bad &&
            I.unpack(make_package({ 'patch/../../evil.rb' => 'x' })) == :bad)

    # Finding it on the bot's release message
    msg = %({"id":"777","attachments":[{"id":"1","filename":"draft-connector-rejuvenation.update","size":5,) +
          %("url":"https://cdn.discordapp.com/a/1/draft-connector-rejuvenation.update?ex=1\\u0026hm=2"},) +
          %({"id":"2","filename":"draft-connector-reborn.update","size":5,) +
          %("url":"https:\\/\\/cdn.discordapp.com\\/a\\/2\\/draft-connector-reborn.update?ex=1\\u0026hm=2"}],"embeds":[]})
    check("the game's own package is found on the release message",
          I.attachment_url(msg, 'draft-connector-reborn.update') ==
            'https://cdn.discordapp.com/a/2/draft-connector-reborn.update?ex=1&hm=2')
    check("and none when the message has none for it", I.attachment_url(msg, 'draft-connector-tectonic.update').nil?)

    # Installing
    File.write('draft_link-Aby.json', '{"webhook":"https://discord.test/api/webhooks/1/tok","trainer":"Aby",' \
                                      '"code":"code1","roster":"555"}')
    gets = []
    package_body = good
    DraftHTTP.define_singleton_method(:get) do |url|
      gets << url
      url.include?('/messages/777') ? msg : url.include?('cdn.discordapp.com/a/2/') ? package_body : nil
    end
    check("the package is fetched from the bot's release message through the link's webhook",
          I.fetch(I.cached) == FILES.to_a.sort_by(&:first) &&
            gets.first == 'https://discord.test/api/webhooks/1/tok/messages/777', gets.inspect)

    FileUtils.mkdir_p('patch/Mods')
    File.write('patch/Mods/zzzz_draft_connector.rb', 'old')
    check("installing puts every file in place",
          I.put(I.unpack(good)) == :ok && File.read('patch/Mods/zzzz_draft_connector.rb') == SCRIPT &&
            File.binread('patch/Graphics/Pictures/Draft/check.png') == PNG && Dir.glob('**/*.draftnew').empty?)
    File.write('patch/Mods/zzzz_draft_connector.rb', 'old')
    FileUtils.rm_rf('patch/Graphics')
    File.write('patch/Graphics', 'a file where a folder goes')
    check("a write that fails changes nothing and leaves nothing behind",
          I.put(I.unpack(good)) == :write && File.read('patch/Mods/zzzz_draft_connector.rb') == 'old' &&
            Dir.glob('**/*.draft{new,old}').empty?)
    File.delete('patch/Graphics')
    FileUtils.mkdir_p('patch/Graphics/Pictures/Draft')
    FileUtils.mkdir_p('patch/Mods/zzzz_draft_connector.rb.draftold/x')   # the second old file can't be moved aside
    File.write('patch/Graphics/Pictures/Draft/check.png', 'old png')
    check("a file that can't be moved in after another was puts the first one back",
          I.put(I.unpack(good)) == :write && File.read('patch/Mods/zzzz_draft_connector.rb') == 'old' &&
            File.read('patch/Graphics/Pictures/Draft/check.png') == 'old png' &&
            Dir.glob('**/*.draft{new,old}') == ['patch/Mods/zzzz_draft_connector.rb.draftold'])
    FileUtils.rm_rf('patch/Mods/zzzz_draft_connector.rb.draftold')

    # The whole run, from the title menu's choice
    $said = []
    $asked = []
    $answer = true
    module Kernel
      def self.pbMessage(t) $said << t end
      def self.pbConfirmMessage(t) $asked << t; $answer end
    end
    module Graphics; def self.update; end; end
    module Input; def self.update; end; end
    exited = false
    begin
      I.run
    rescue SystemExit
      exited = true
    end
    check("choosing it asks, installs, says so and closes the game",
          $asked.last.to_s.include?('to 1.16.0') && exited && $said.last.include?('now 1.16.0') &&
            File.read('patch/Mods/zzzz_draft_connector.rb') == SCRIPT, $said.inspect)
    I.instance_variable_set(:@done, false)   # as after the restart
    File.write('patch/Mods/zzzz_draft_connector.rb', 'old')
    $answer = false
    I.run
    check("saying no changes nothing", File.read('patch/Mods/zzzz_draft_connector.rb') == 'old')
    $answer = true
    package_body = tampered
    I.run
    check("a download that doesn't check out is told and changes nothing",
          $said.last.include?("didn't check out") && File.read('patch/Mods/zzzz_draft_connector.rb') == 'old')
    package_body = nil
    I.run
    check("offline is told and changes nothing",
          $said.last.include?("couldn't be downloaded") && File.read('patch/Mods/zzzz_draft_connector.rb') == 'old')

    # Restarting after an install. The engine's platform and Game.exe decide whether it can.
    package_body = good
    linux = RUBY_PLATFORM
    check("a game that isn't the Windows engine closes as before", !I.relaunchable?)
    Object.send(:remove_const, :RUBY_PLATFORM)
    Object.const_set(:RUBY_PLATFORM, 'x64-mingw-ucrt')
    check("the Windows engine without its Game.exe closes too", !I.relaunchable?)
    File.write('Game.exe', 'exe')
    $joiplay = true
    check("and JoiPlay, which runs the files without it", !I.relaunchable?)
    $joiplay = false
    check("otherwise it can restart", I.relaunchable?)

    $spawned = []
    $spawn_fails = false
    Process.singleton_class.send(:alias_method, :__spawn, :spawn)
    Process.singleton_class.send(:alias_method, :__detach, :detach)
    Process.define_singleton_method(:spawn) { |*a| raise Errno::ENOENT if $spawn_fails; $spawned << a; 123 }
    Process.define_singleton_method(:detach) { |_| nil }
    install = lambda do
      I.instance_variable_set(:@done, false)
      $game_restarting = nil
      $spawned.clear
      $said.clear
      File.write('patch/Mods/zzzz_draft_connector.rb', 'old')
      begin
        I.run
        false
      rescue SystemExit
        true
      end
    end
    exe = File.expand_path('Game.exe')
    check("an install starts the game again, then closes this one",
          install.call && $spawned == [[[exe, exe]]] && $said.last.include?('will restart') && $game_restarting &&
            $asked.last.include?('restarts afterwards'), $said.inspect)
    check("and offers nothing more until it has", I.available.nil?)
    $DEBUG = true
    install.call
    $DEBUG = false
    check("a game in debug mode restarts in debug mode", $spawned == [[[exe, exe], 'debug']], $spawned.inspect)
    $spawn_fails = true
    check("a restart that fails closes the game and says to start it",
          install.call && $said.last.include?('start it again') && $spawned.empty? && !$game_restarting, $said.inspect)
    $spawn_fails = false

    # Reborn Tools' waiting update runs before the restart, so the two share one.
    $tools = nil
    module RebornTools
      def self.available() $tools && '1.6.0' end
      def self.run
        $tool_runs += 1
        $tools.call
      end
    end
    $tool_runs = 0
    check("without a Reborn Tools update waiting, it isn't run", install.call && $tool_runs == 0 && $spawned.size == 1)
    $tools = -> {}
    check("a declined Reborn Tools update still restarts once", install.call && $tool_runs == 1 && $spawned.size == 1)
    $tools = -> { $said << 'Reborn Tools is now 1.6.0. The game will close: start it again to play.'; exit }
    check("one that installs and only closes is restarted over, and the player is told not to do it by hand",
          install.call && $spawned.size == 1 && $said.last.include?('restart by itself'), $said.inspect)
    $tools = -> { $spawned << :tools; $game_restarting = true; exit }
    check("one that restarts the game itself starts no second copy", install.call && $spawned == [:tools], $spawned.inspect)
    $tools = -> { raise 'broke' }
    check("one that fails doesn't stop the restart", install.call && $spawned.size == 1)
    $tools = nil

    Process.singleton_class.send(:alias_method, :spawn, :__spawn)
    Process.singleton_class.send(:alias_method, :detach, :__detach)
    Object.send(:remove_const, :RUBY_PLATFORM)
    Object.const_set(:RUBY_PLATFORM, linux)
    File.delete('Game.exe')
    I.instance_variable_set(:@done, false)

    # The overworld's update message points to the title menu while it offers one
    DraftUpdate.need = ['1.16.0', Time.now.to_i + 600]
    check("the update reminder points to the title menu", DraftUpdate.message.include?('Update Draft Connector on the title'))
    $version = '1.16.0'
    DraftUpdate.need = ['1.17.0', Time.now.to_i + 600]
    check("and to Discord when the menu has nothing to offer", DraftUpdate.message.end_with?('/connector in Discord.'))
    DraftUpdate.need = nil
    $version = '1.15.0'

    # The title menu (Scripts/Load.rb): Reborn's pbStartScene(commands, showContinue, ...), Rejuvenation's
    # pbStartScene(commands, ids, ...); both pbChoose(commands).
    class PokemonLoadScene
      attr_reader :shown, :ids
      attr_accessor :picks
      def pbStartScene(commands, second, trainer, framecount, mapid) @shown = commands; @ids = second end
      def pbChoose(commands) commands.equal?(@shown) ? @picks.shift : :wrong_list end
    end
    DraftHook.install
    runs = 0
    I.singleton_class.send(:alias_method, :__run, :run)
    I.define_singleton_method(:run) { runs += 1 }

    commands = %w[Continue New\ Game Options]
    scene = PokemonLoadScene.new
    scene.pbStartScene(commands, true, nil, 0, 1)
    check("Reborn's title menu shows the update just above New Game, the game's list untouched",
          scene.shown == ['Continue', 'Update Draft Connector: 1.16.0', 'New Game', 'Options'] &&
            commands == %w[Continue New\ Game Options] && scene.ids == true)
    scene.picks = [1, 2]
    check("choosing it runs the update and stays on the menu; the next choice answers in the game's numbering",
          scene.pbChoose(commands) == 1 && runs == 1)
    scene.picks = [0]
    check("choices above it keep their numbers", scene.pbChoose(commands) == 0)
    scene.picks = [3]
    check("and choices below it move back one", scene.pbChoose(commands) == 2)

    ids = %i[Continue NewGame Options]
    scene.pbStartScene(commands, ids, nil, 0, 1)
    check("Rejuvenation's ids get the entry in the same place, its own list untouched",
          scene.ids == %i[Continue DraftConnector NewGame Options] && ids == %i[Continue NewGame Options])

    # The entry's panel is red (Scripts/Load.rb's PokemonLoadPanel): Rejuvenation's draws a title in @colors, which
    # its MAJOR_COLOR is; Reborn's picks a colour by the title's first words, so the entry is drawn again in its red.
    Color = Struct.new(:r, :g, :b) unless defined?(Color)
    Rect = Struct.new(:x, :y, :w, :h) unless defined?(Rect)
    class PanelBitmap
      attr_reader :drawn
      def initialize() @drawn = [] end
      def clear() @drawn.clear end
      def blt(*) @drawn << :background end
      def disposed?() false end
      def bitmap() self end
      def width() 600 end
    end
    class RejuvPanel   # Rejuvenation: a title in @colors, else the plain one
      MAJOR_COLOR = [:red, :dark_red]
      attr_reader :drawn
      def initialize(title) @title = title; refresh end
      def refresh() @drawn = [@title, @colors || [:plain]] end
    end
    class RebornPanel  # Reborn: the background, then the title in the colour its first words pick
      attr_accessor :bitmap
      def initialize(title)
        @title, @bgbitmap, @refreshBitmap, self.bitmap = title, PanelBitmap.new, true, PanelBitmap.new
        refresh
      end
      def refresh
        return if @refreshing
        return unless @refreshBitmap
        @refreshBitmap = false
        bitmap.clear
        bitmap.blt
        bitmap.drawn << [@title, :plain]
      end
      def pbDrawTextPositions(bitmap, list) list.each { |t| bitmap.drawn << [t[0], t[4], t[5]] } end
    end
    red = [Color.new(240, 72, 88), Color.new(100, 40, 40)]
    {RejuvPanel => ->(p) { p.drawn == ['Update Draft Connector: 1.16.0', [:red, :dark_red]] },
     RebornPanel => ->(p) { p.bitmap.drawn == [:background, ['Update Draft Connector: 1.16.0', *red]] }}.each do |panel, red_entry|
      Object.send(:remove_const, :PokemonLoadPanel) if defined?(PokemonLoadPanel)
      Object.const_set(:PokemonLoadPanel, Class.new(panel))
      DraftHook.install
      check("#{panel.name}: the update entry's panel is red", red_entry.(PokemonLoadPanel.new('Update Draft Connector: 1.16.0')))
      other = PokemonLoadPanel.new('New Game')
      check("#{panel.name}: every other panel is the game's own",
            panel == RejuvPanel ? other.drawn == ['New Game', [:plain]] : other.bitmap.drawn == [:background, ['New Game', :plain]])
    end

    $version = '1.16.0'
    scene.pbStartScene(commands, true, nil, 0, 1)
    scene.picks = [1]
    check("with nothing newer the menu is the game's own", scene.shown.equal?(commands) && scene.pbChoose(commands) == 1)
    I.singleton_class.send(:alias_method, :run, :__run)
  end
end

# The release refuses a signing key that isn't the games' own (tools/build.rb), before it tags anything.
define_method(:games_key) { KEY.n.to_i }
check("the release signs with the games' key", signing_key(KEY.to_pem).n == KEY.n)
refused = begin
  signing_key(OTHER_KEY.to_pem)
  false
rescue SystemExit
  true
end
check("and refuses any other key", refused)
