# Updating from Tectonic's title menu (games/tectonic/install.rb): the package is the release's Tectonic folder, and
# the update also rebuilds the connector's entry in Data/PluginScripts.rxdata, which the game runs its plugins from
# unless started in Debug mode. Then the menu entry on Chasm Multiple Save's title screen, its red panel, and the
# roster read when the party or PC opens. The checks the package itself must pass are core's, in test_install.rb.
require 'zlib'
require 'openssl'
require_relative 'support/tectonic'

I = DraftInstall
KEY = OpenSSL::PKey::RSA.new(2048)
I.send(:remove_const, :KEY_N)
I.const_set(:KEY_N, KEY.n.to_i)
$version = '1.15.0'
DraftGame.define_singleton_method(:connector_version) { $version }

check("the Tectonic build has the title menu updater", I.game == 'tectonic' && DraftGame.respond_to?(:install_files))

SCRIPT_PATH = 'Plugins/Draft Connector/Draft Connector.rb'
NEW_SCRIPT = File.binread(TEC_SCRIPT)
package_text = package(TEC_DIR, 'tectonic', '1.16.0', KEY)

# Data/PluginScripts.rxdata as the game's PluginManager.compilePlugins writes it: [name, meta, [[file, deflated]]].
def compiled_plugins(connector = true)
  plugins = [['Chasm Game Data', { name: 'Chasm Game Data', credits: ['Zinnia'] }, [['Trainer.rb', Zlib::Deflate.deflate('a')]]]]
  if connector
    plugins << ['Draft Connector', { name: 'Draft Connector', version: '1.15.0', dependencies: ['Chasm Modding Base'],
                                     credits: ['macbrack/pokemon-draft-connector'] },
                [['Draft Connector.rb', Zlib::Deflate.deflate('old connector')]]]
  end
  plugins << ['Chasm Cable Club', { name: 'Chasm Cable Club', version: '2.7' }, [['001_Settings.rb', Zlib::Deflate.deflate('b')]]]
end

def write_game(plugins)
  FileUtils.rm_rf(%w[Data Plugins Graphics])
  FileUtils.mkdir_p(['Data', 'Plugins/Draft Connector'])
  File.binwrite('Data/PluginScripts.rxdata', plugins.is_a?(String) ? plugins : Marshal.dump(plugins))
  File.write(SCRIPT_PATH, 'old connector')
end

def read_compiled
  File.open('Data/PluginScripts.rxdata', 'rb') { |f| Marshal.load(f) }
end

Dir.mktmpdir do |folder|
  Dir.chdir(folder) do
    files = I.unpack(package_text)
    check("the release's Tectonic folder unpacks: the plugin, its meta.txt and the marks' pictures",
          files.is_a?(Array) && files.map(&:first).include?(SCRIPT_PATH) &&
            files.map(&:first).include?('Plugins/Draft Connector/meta.txt') &&
            files.any? { |path, _| path.start_with?('Graphics/Pictures/Draft/') }, files.inspect[0, 200])

    # Rebuilding the compiled plugins
    write_game(compiled_plugins)
    before = read_compiled
    written, start = DraftGame.install_files(files, '1.16.0')
    check("the update also writes the compiled plugins, last", start.nil? && written[0...-1] == files &&
          written.last.first == 'Data/PluginScripts.rxdata')
    check("putting it in place", I.put(written) == :ok && File.binread(SCRIPT_PATH) == NEW_SCRIPT &&
          Dir.glob('**/*.draft{new,old}').empty?)
    after = read_compiled
    name, meta, scripts = after[1]
    check("the connector's entry is the new script, compiled as the game compiles it",
          name == 'Draft Connector' && scripts.map(&:first) == ['Draft Connector.rb'] &&
            Zlib::Inflate.inflate(scripts[0][1]) == NEW_SCRIPT)
    check("at the new version, the rest of its meta as the game compiled it",
          meta == before[1][1].merge(version: '1.16.0'))
    check("every other plugin is left as it was, in the same order",
          after.map(&:first) == before.map(&:first) && after[0] == before[0] && after[2] == before[2])

    write_game(compiled_plugins(false))
    alone, start = DraftGame.install_files(files, '1.16.0')
    check("compiled plugins without the connector get the package alone, and the player starts once in Debug",
          alone == files && start.include?('Debug Game.bat'))
    write_game('not marshal data')
    alone, start = DraftGame.install_files(files, '1.16.0')
    check("and so do compiled plugins that can't be read", alone == files && start.include?('Debug Game.bat'))
    check("a package without the plugin's script changes no compiled plugins",
          DraftGame.install_files([['Graphics/x.png', 'png']], '1.16.0') == [[['Graphics/x.png', 'png']], nil])

    # The whole run, from the title menu's choice
    File.write('draft_link-Aby.json', '{"webhook":"https://discord.test/api/webhooks/1/tok","trainer":"Aby",' \
                                      '"code":"code1","roster":"555"}')
    I.offer = ['1.16.0', '777', 'code1']
    msg = %({"id":"777","attachments":[{"id":"2","filename":"draft-connector-tectonic.update","size":5,) +
          %("url":"https://cdn.discordapp.com/a/2/draft-connector-tectonic.update?ex=1"}],"embeds":[]})
    DraftHTTP.define_singleton_method(:get) do |url|
      url.include?('/messages/777') ? msg : url.include?('cdn.discordapp.com/a/2/') ? package_text : nil
    end
    $said = []
    module Kernel
      def self.pbMessage(t) $said << t end
      def self.pbConfirmMessage(_t) true end
    end
    module Graphics; def self.update; end; end
    module Input; def self.update; end; end
    # Tectonic's message window functions are top-level methods (Messages.rb), not Kernel's.
    $windows = []
    def pbCreateMessageWindow() $windows << [:open]; :window end
    def pbMessageDisplay(window, text) $windows << [:show, window, text] end
    def pbDisposeMessageWindow(window) $windows << [:close, window] end

    spawned = []
    I.define_singleton_method(:relaunchable?) { true }
    I.define_singleton_method(:relaunch) { spawned << :new; true }
    write_game('not marshal data')
    begin
      I.run
    rescue SystemExit
      nil
    end
    check("compiled plugins that can't be read: the plugin goes in and the player is told to start in Debug once",
          $said.last.include?('Debug Game.bat') && File.binread(SCRIPT_PATH) == NEW_SCRIPT &&
            File.binread('Data/PluginScripts.rxdata') == 'not marshal data')
    check("the download shows the game's own message window meanwhile",
          $windows.first == [:open] && $windows[1][0..1] == [:show, :window] &&
            $windows[1][2].include?('Downloading') && $windows[2] == [:close, :window], $windows.inspect)

    check("an install that needs a Debug start only closes: it isn't restarted into", spawned.empty?)

    write_game(compiled_plugins)
    I.instance_variable_set(:@done, false)   # as after the restart
    exited = false
    begin
      I.run
    rescue SystemExit
      exited = true
    end
    check("choosing it installs the plugin and its compiled entry, then restarts the game",
          exited && spawned == [:new] && $said.last.include?('will restart') && File.binread(SCRIPT_PATH) == NEW_SCRIPT &&
            Zlib::Inflate.inflate(read_compiled[1][2][0][1]) == NEW_SCRIPT, $said.inspect)
  end
end

I.instance_variable_set(:@done, false)

# The title menu: PokemonLoadScreen#pbStartLoadScreen shows its commands through PokemonLoad_Scene.
class PokemonLoad_Scene
  attr_reader :shown, :continue
  attr_accessor :picks
  def pbStartScene(commands, show_continue, trainer, frame_count, map_id) @shown = commands; @continue = show_continue end
  def pbChoose(commands) commands.equal?(@shown) ? @picks.shift : :wrong_list end
end
DraftHook.install
runs = 0
I.define_singleton_method(:run) { runs += 1 }
commands = ['Continue', 'Load Game', 'New Game', 'Options', 'Quit Game']
scene = PokemonLoad_Scene.new
scene.pbStartScene(commands, false, nil, 0, 0)
check("Tectonic's title menu shows the update just above New Game, the game's list untouched",
      scene.shown == ['Continue', 'Load Game', 'Update Draft Connector: 1.16.0', 'New Game', 'Options', 'Quit Game'] &&
        commands.length == 5 && scene.continue == false)
scene.picks = [2, 3]
check("choosing it runs the update and stays; the next choice answers in the game's numbering",
      scene.pbChoose(commands) == 2 && runs == 1)
scene.picks = [5]
check("Quit Game is still Quit Game", scene.pbChoose(commands) == 4)
$version = '1.16.0'
scene.pbStartScene(commands, false, nil, 0, 0)
scene.picks = [2]
check("with nothing newer the menu is the game's own", scene.shown.equal?(commands) && scene.pbChoose(commands) == 2)
$version = '1.15.0'

# The entry's panel (PokemonLoadPanel#refresh): the background, then the title in the game's own red.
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
class PokemonLoadPanel
  attr_reader :bitmap
  def initialize(title, continue = false)
    @title, @isContinue, @bgbitmap, @bitmap, @refreshBitmap = title, continue, PanelBitmap.new, PanelBitmap.new, true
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
  def pbDrawTextPositions(bitmap, list) list.each { |t| bitmap.drawn << [t[0], t[2], t[4], t[5]] } end
end
DraftHook.install
check("the update entry's panel is red",
      PokemonLoadPanel.new('Update Draft Connector: 1.16.0').bitmap.drawn ==
        [:background, ['Update Draft Connector: 1.16.0', 2, Color.new(240, 72, 88), Color.new(160, 64, 64)]])
check("every other panel is the game's own", PokemonLoadPanel.new('New Game').bitmap.drawn == [:background, ['New Game', :plain]])

# Opening the party or the PC reads the roster at once.
class PokemonPartyScreen; def pbPokemonScreen; :party; end; end
class PokemonStorageScreen; def pbStartScreen(command, able = nil) command; end; end
DraftHook.install
asked = 0
DraftRoster.define_singleton_method(:soon) { |*| asked += 1 }
check("opening the party reads the roster", PokemonPartyScreen.new.pbPokemonScreen == :party && asked == 1)
check("and so does opening the PC", PokemonStorageScreen.new.pbStartScreen(2) == 2 && asked == 2)
