# Updating the connector from the game itself: the title menu's "Update Draft Connector" (each game's title hook,
# games/<game>/install.rb) downloads the newest release from the draft bot, checks it was signed by this repo's
# release, puts its files in place and restarts the game on the new version (closing it where it can't start itself).
#
# Where it comes from: every roster the bot sends (core/roster.rb) offers the newest release, as a line after it from
# the bot's own address, an embed on the roster message through the webhook:
#
#   draft-connector v1 <version> <where>
#
# A link with the bot's address fetches the package for this game (`draft-connector-<game>.update`) from it (<where>
# is `package`); an older link from the message the bot posted it with through the webhook (<where> is its id). The
# repo is private, the bot's address is public and the webhook is in every player's link file, so none of them is
# trusted: the package is signed by the release workflow (tools/build.rb, `package`) and only a package whose
# signature checks out against KEY, for this game and newer than this connector, is installed. Nothing on disk
# changes otherwise.
#
# The newest offer read is kept in `draft_connector.txt` next to the link files, so the title menu knows of it before
# any roster is read this session; `look` reads a roster once at start to catch a release that came out meanwhile.
# The contract: poke-drafter docs/game-sync-spec.md, section 7.
module DraftInstall
  PREFIX = 'draft-connector v1 '
  CACHE_FILE = 'draft_connector.txt'
  PACKAGE = 'draft-connector-%s.update'
  MAGIC = 'draft-connector-update v1'
  EXE = 'Game.exe'   # every supported game's executable, beside which it runs
  # The release workflow's signing key (UPDATE_SIGNING_KEY's public half): RSA, PKCS#1 v1.5 with SHA-256.
  KEY_N = %w[
    F0A5358878E99F3FFB2E03548E478D050567360F2A1FB66D3DB64DD17986107653A67621A884F52F496AF949FAB38B48
    E2E0F456C3B39F9609D352B03EFBE5AA33FB63E89496F10B5F9A949B555924E41C6BA830A4EE797A692ECB445E72E916
    8E911627B7F999EAABA78A2421AC001ABEF32B99B3443CAE405DB5BAF3C94568DA1B4C7EF0EF2775697A34424FE2617F
    64F922C107F08B1DFD628343DC71C2B2E28458E1D3E7C6734974D67D40E7F980E3FA510903DC82422CE0A42E5DA4DFE3
    80DA40F672C37DD0CE09206585B9859332763CAB372F4C1127267558DCB8FC21BE50C1A632F8658B4F4146F4679832F6
    85CFA6E3A28FE749105BBCEAB11426155228C17384E8E93FED9541951214682AEBDAF5E157B4B5ABCDB24D2632647C29
    55B986E4DCE3A1C446E7D6C07520CB50277774C180F7461A22C91EE58F20B698A7BF33FB00BCDB884C23E1609FFE6984
    DE6E6FD205B0A32140965B43BE26D0350A29594F037F8E0D0839B0A0BFE8CCB783CF500D960C04AFAC19E6FE8C029FBB
  ].join.hex
  KEY_E = 65_537
  DIGEST_INFO = ['3031300d060960864801650304020105000420'].pack('H*')   # SHA-256's, RFC 8017 section 9.2
  SAFE_PATH = %r{\A(?!/)(?![A-Za-z]:)(?:[A-Za-z0-9 _.-]+/)*[A-Za-z0-9 _.-]+\z}

  @offer = nil               # [version, where (`package` or a message id), link code] read last, or nil
  @thread = nil
  @done = false               # this session installed an update; the new version runs from the next start

  class << self
    attr_accessor :offer, :thread
    attr_accessor :menu_entry   # the title menu's entry as each game's install.rb last showed it, to colour its panel

    # This game's name as the build stamped it (tools/build.rb), nil in a build without one.
    def game
      defined?(DRAFT_CONNECTOR_GAME) ? DRAFT_CONNECTOR_GAME : nil
    end

    # The offer in the bot's answer with the roster (its own lines, or a roster message's JSON), nil when it carries
    # none.
    def parse(body)
      m = body.to_s.match(/(?:^|"description"\s*:\s*")#{Regexp.escape(PREFIX)}(\d+\.\d+\.\d+) (\d+|package)(?:"|\r?$)/)
      m && [m[1], m[2]]
    end

    # A roster message was read (background thread, core/roster.rb or `look`) through the link with `code`: its
    # offer, kept for the title menu. A message without one leaves the last (an older bot, or one between releases).
    def read(body, code)
      found = parse(body)
      return if found.nil?
      @offer = found + [code.to_s]
      save_cache(@offer)
    end

    # The version the title menu offers, nil when there's nothing newer than this connector to install.
    def available
      offer = @offer || cached
      !@done && offer && newer?(offer[0]) ? offer[0] : nil
    end

    def newer?(version)
      have = DraftUpdate.version(DraftGame.connector_version)
      want = DraftUpdate.version(version)
      !have.nil? && !want.nil? && (have <=> want) == -1
    end

    # Once as the game starts (the connector loads before the title screen): read a roster on a background thread for
    # a release out since the last session. Never raises.
    def look
      link = DraftTracker.links.find { |l| DraftRoster.key(l) }
      return if link.nil? || game.nil?
      id = DraftRoster.key(link)
      code = link['code']
      @thread = Thread.new do
        read(DraftRoster.fetch(link, id).to_s, code)
      rescue StandardError
        nil   # an exception that escapes a thread stops the game with $DEBUG on
      end
    rescue StandardError
      nil
    end


    # The title menu's choice: asks, downloads on a background thread while a message says so, then installs and
    # restarts the game. On the game's thread; every failure is told and changes nothing.
    def run
      version = available
      return say(_INTL("The Pokémon Draft Connector is up to date.")) if version.nil?
      return unless confirm(question(version))
      result = nil
      worker = Thread.new do
        result = begin
          fetch(@offer || cached)
        rescue StandardError, ScriptError
          :download
        end
      end
      wait(worker, _INTL("Downloading the Pokémon Draft Connector {1}...", version))
      files = result
      return say(failure(files)) unless files.is_a?(Array)
      files, start = DraftGame.install_files(files, @installed)
      written = put(files)
      return say(failure(written)) unless written == :ok
      @done = true
      finish(start)
    rescue StandardError => e
      echoln("Draft install failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      say(failure(:download))
    end

    def question(version)
      if relaunchable?
        return _INTL("Update the Pokémon Draft Connector to {1}? The game restarts afterwards.", version)
      end
      _INTL("Update the Pokémon Draft Connector to {1}? The game closes afterwards; start it again to play on the " \
            "new version.", version)
    end

    # Once the files are in: the game starts again on them, or closes and says how to (`start`: a game that has to be
    # started a particular way, DraftGame.install_files). Another mod's waiting update runs first (DraftGame.
    # other_updates), so the two share one restart.
    def finish(start)
      if start
        say(start)
        exit
      end
      begin
        DraftGame.other_updates
      rescue SystemExit
        raise if $game_restarting   # it started the game again itself
      rescue StandardError, ScriptError => e
        echoln("Draft install: another update failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      end
      if relaunchable?
        say(_INTL("The Pokémon Draft Connector is now {1}. The game will restart by itself.", @installed))
        exit if relaunch
      end
      say(_INTL("The Pokémon Draft Connector is now {1}. The game will close: start it again to play.", @installed))
      exit
    end

    # Whether the game can start itself again: the Windows engine (Wine and Proton included) with its Game.exe here.
    # JoiPlay runs the Windows files without it.
    def relaunchable?
      !$joiplay && RUBY_PLATFORM.match?(/mingw|mswin/) && File.file?(EXE)
    end

    # Starts another copy of the game, in debug mode when this one is; whether it started. `$game_restarting` tells
    # any other updater that shares the title screen that it's done, so only one copy starts.
    def relaunch
      exe = File.expand_path(EXE)
      Process.detach(Process.spawn([exe, exe], *($DEBUG ? ['debug'] : [])))
      $game_restarting = true
    rescue StandardError, ScriptError => e
      echoln("Draft install: restart failed: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      false
    end

    # The package for this game, checked, as [[path, bytes], ...]; or why not (a Symbol, `failure`). Background thread.
    def fetch(offer)
      return :no_offer if offer.nil?
      link = DraftTracker.links.find { |l| l['code'] == offer[2] } || DraftTracker.links.first
      return :no_link if link.nil?
      text = if offer[1] == 'package'   # offered by the bot's own address: fetched from it
               DraftTracker.deliver(link, 'package', "#{link['code']}\n#{game}", 'text/plain')
             else
               return :no_link unless offer[1].match?(/\A\d+\z/) && link['webhook']
               body = DraftHTTP.get("#{link['webhook'].split('?').first.sub(%r{/+\z}, '')}/messages/#{offer[1]}")
               return :download if body.nil?
               url = attachment_url(body, format(PACKAGE, game))
               return :no_package if url.nil?
               DraftHTTP.get(url)
             end
      return :download if text.nil?
      unpack(text)
    end

    # The download link of the attachment called `name` in a message's JSON, nil when it has none.
    def attachment_url(body, name)
      list = body[/"attachments"\s*:\s*\[(.*?)\]\s*[,}]/m, 1].to_s
      list.scan(/\{[^{}]*\}/).each do |item|
        next unless json_value(item, 'filename') == name
        url = json_value(item, 'url')
        return url if url.to_s.start_with?('https://')
      end
      nil
    end

    def json_value(item, key)
      m = item.match(/"#{key}"\s*:\s*"((?:[^"\\]|\\.)*)"/)
      m && m[1].gsub(/\\u([0-9a-fA-F]{4})/) { [$1.hex].pack('U') }.gsub(/\\(.)/, '\1')
    end

    # A package: its header lines (MAGIC, `game`, `version`, then `file <path> <size> <sha256>` per file), the
    # header's signature (`signature <base64>`), then each file as `data <base64>` in the header's order. The files,
    # or why not: a package that isn't signed by KEY, is for another game, isn't newer than this connector or whose
    # files don't match the header is refused whole.
    def unpack(text)
      m = text.to_s.b.match(/^signature ([A-Za-z0-9+\/=]+)\n/)
      return :bad if m.nil? || !verify(m.pre_match, m[1].unpack1('m'))
      head, rest = m.pre_match, m.post_match
      lines = head.force_encoding('utf-8').split("\n")
      return :bad unless lines.shift == MAGIC
      fields = lines.map { |l| l.split(' ', 2) }
      return :other_game unless fields.include?(['game', game.to_s])
      version = fields.find { |k, _| k == 'version' }&.last
      return :not_newer unless version && newer?(version)
      want = fields.select { |k, _| k == 'file' }.map { |_, v| v.match(/\A(.+) (\d+) ([0-9a-f]{64})\z/)&.captures }
      data = rest.split("\n").map { |l| l.start_with?('data ') ? l[5..].unpack1('m') : nil }
      return :bad if want.empty? || want.include?(nil) || data.length != want.length || data.include?(nil)
      files = want.zip(data).map do |(path, size, sum), bytes|
        return :bad unless path.match?(SAFE_PATH) && !path.split('/').include?('..')
        return :bad unless bytes.bytesize == size.to_i && sha256(bytes).unpack1('H*') == sum
        [path, bytes]
      end
      @installed = version
      files
    end

    # Whether `sig` is KEY's RSA signature of `data` (PKCS#1 v1.5, SHA-256), worked out here so it needs no
    # library the engine may lack.
    def verify(data, sig)
      k = (KEY_N.bit_length + 7) / 8
      return false if KEY_N.zero? || sig.bytesize != k
      s = sig.unpack1('H*').to_i(16)
      return false if s >= KEY_N
      em = s.pow(KEY_E, KEY_N).to_s(16).rjust(k * 2, '0')
      t = DIGEST_INFO + sha256(data)
      em == ("0001#{'ff' * (k - t.bytesize - 3)}00" + t.unpack1('H*'))
    end

    # SHA-256 of a String: the engine's OpenSSL or Digest when loaded (Rebornverse, after Net::HTTP), else Ruby's own.
    def sha256(data)
      return OpenSSL::Digest::SHA256.digest(data) if defined?(OpenSSL::Digest::SHA256)
      return Digest::SHA256.digest(data) if defined?(Digest::SHA256)
      Sha256.digest(data)
    end

    # The files written beside their places, the old ones moved aside, then the new ones moved in. A failure at any
    # step puts every old file back, so the game is never left half updated. :ok, or :write.
    def put(files)
      files.each do |path, bytes|
        make_dirs(File.dirname(path))
        File.binwrite("#{path}.draftnew", bytes)
      end
      moved = []
      files.each do |path, _|
        File.rename(path, "#{path}.draftold") if File.exist?(path)
        moved << path
        File.rename("#{path}.draftnew", path)
      end
      files.each { |path, _| File.delete("#{path}.draftold") if File.exist?("#{path}.draftold") rescue nil }
      :ok
    rescue StandardError
      undo(files, moved || [])
      :write
    end

    # Back to the files as they were: what was moved in goes, what was moved aside comes back.
    def undo(files, moved)
      moved.each do |path|
        if File.exist?("#{path}.draftold")
          File.delete(path) if File.exist?(path)
          File.rename("#{path}.draftold", path)
        elsif File.exist?(path) && !File.exist?("#{path}.draftnew")
          File.delete(path)   # new to this version: there was nothing before it
        end
      rescue StandardError
        nil
      end
      files.each { |path, _| File.delete("#{path}.draftnew") if File.exist?("#{path}.draftnew") rescue nil }
    end

    def make_dirs(dir)
      return if dir == '.' || File.directory?(dir)
      make_dirs(File.dirname(dir))
      Dir.mkdir(dir)
    end

    # The title menu's entry, on the game's title scene class (`scene`, named): shown while there's a newer connector
    # to install, just above "New Game", as each game shows its own updates near the top.
    #
    # Each game's load screen builds its commands (Rejuvenation also an id per command) and then works out what a
    # choice means from its own numbering. So the game's lists are never changed: the scene is shown a copy with the
    # entry in it, and pbChoose, asked with the game's list, picks from the copy and answers in the game's numbering.
    # The entry itself runs the update and stays on the menu. Each game's install.rb colours the entry's panel.
    def title_menu(scene)
      DraftHook.around(scene, :pbStartScene, :install) do |game, commands, second, *rest|
        @draft_menu = nil
        version = DraftInstall.available
        if version && commands.is_a?(Array)
          at = commands.index(_INTL("New Game")) || commands.length
          shown = commands.dup.insert(at, DraftInstall.menu_entry = _INTL("Update Draft Connector: {1}", version))
          second = second.dup.insert(at, :DraftConnector) if second.is_a?(Array)   # Rejuvenation's ids
          @draft_menu = [commands, shown, at]
          commands = shown
        end
        game.call(commands, second, *rest)
      end

      DraftHook.around(scene, :pbChoose, :install) do |game, commands, *rest|
        menu = @draft_menu
        return game.call(commands, *rest) unless menu && commands.equal?(menu[0])
        loop do
          index = game.call(menu[1], *rest)
          return index > menu[2] ? index - 1 : index unless index == menu[2]
          DraftInstall.run
        end
      end
    end

    def failure(why)
      case why
      when :no_offer, :no_link, :no_package
        _INTL("The draft bot has no update for this game yet. Get the newest connector with /connector in Discord.")
      when :other_game, :bad
        _INTL("The update didn't check out, so nothing was changed. Get it with /connector in Discord instead.")
      when :not_newer
        _INTL("The Pokémon Draft Connector is up to date.")
      when :write
        _INTL("The update couldn't be written to the game folder, so nothing was changed. Get it with /connector in " \
              "Discord instead.")
      else
        _INTL("The update couldn't be downloaded. Check your connection and try again.")
      end
    end

    # The engine's message box over the title screen while `worker` runs, kept drawing so the game doesn't freeze.
    def wait(worker, text)
      window = engine(:pbCreateMessageWindow)
      engine(:pbMessageDisplay, window, "#{text}\\wtnp[0]") if window
      while worker.alive?
        Graphics.update
        Input.update
        window.update if window.respond_to?(:update)
      end
    ensure
      engine(:pbDisposeMessageWindow, window) if window
    end

    # One of the engine's message functions: Kernel's in the Rebornverse games, a top-level method (private to every
    # object) in Tectonic. nil when the game has neither.
    def engine(name, *args)
      return Kernel.send(name, *args) if Kernel.respond_to?(name)
      respond_to?(name, true) ? send(name, *args) : nil
    end

    def say(text)
      DraftUpdate.say(text)
    end

    def confirm(text)
      Kernel.respond_to?(:pbConfirmMessage) ? Kernel.pbConfirmMessage(text) : pbConfirmMessage(text)
    end

    # The cache: "<version> <where> <link code>".
    def cached
      return nil unless File.exist?(CACHE_FILE)
      v, id, code = File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split
      DraftUpdate.version(v) && id.to_s.match?(/\A(\d+|package)\z/) ? [v, id, code.to_s] : nil
    rescue StandardError
      nil
    end

    def save_cache(offer)
      return if cached == offer
      File.write("#{CACHE_FILE}.tmp", "#{offer.join(' ')}\n")
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the offer still holds for this session
    end
  end

  # SHA-256 (FIPS 180-4) for an engine with neither OpenSSL nor Digest loaded.
  module Sha256
    K = %w[428a2f98 71374491 b5c0fbcf e9b5dba5 3956c25b 59f111f1 923f82a4 ab1c5ed5 d807aa98 12835b01 243185be 550c7dc3
           72be5d74 80deb1fe 9bdc06a7 c19bf174 e49b69c1 efbe4786 0fc19dc6 240ca1cc 2de92c6f 4a7484aa 5cb0a9dc 76f988da
           983e5152 a831c66d b00327c8 bf597fc7 c6e00bf3 d5a79147 06ca6351 14292967 27b70a85 2e1b2138 4d2c6dfc 53380d13
           650a7354 766a0abb 81c2c92e 92722c85 a2bfe8a1 a81a664b c24b8b70 c76c51a3 d192e819 d6990624 f40e3585 106aa070
           19a4c116 1e376c08 2748774c 34b0bcb5 391c0cb3 4ed8aa4a 5b9cca4f 682e6ff3 748f82ee 78a5636f 84c87814 8cc70208
           90befffa a4506ceb bef9a3f7 c67178f2].map(&:hex).freeze
    H0 = %w[6a09e667 bb67ae85 3c6ef372 a54ff53a 510e527f 9b05688c 1f83d9ab 5be0cd19].map(&:hex).freeze
    M = 0xffffffff

    def self.digest(data)
      bytes = data.b
      bytes += "\x80".b + ("\0".b * ((55 - bytes.bytesize) % 64)) + [bytes.bytesize * 8].pack('Q>')
      h = H0.dup
      bytes.unpack('N*').each_slice(16) do |chunk|
        w = chunk.dup
        (16...64).each do |i|
          s0 = rotr(w[i - 15], 7) ^ rotr(w[i - 15], 18) ^ (w[i - 15] >> 3)
          s1 = rotr(w[i - 2], 17) ^ rotr(w[i - 2], 19) ^ (w[i - 2] >> 10)
          w << ((w[i - 16] + s0 + w[i - 7] + s1) & M)
        end
        a, b, c, d, e, f, g, hh = h
        64.times do |i|
          t1 = (hh + (rotr(e, 6) ^ rotr(e, 11) ^ rotr(e, 25)) + ((e & f) ^ (~e & g)) + K[i] + w[i]) & M
          t2 = ((rotr(a, 2) ^ rotr(a, 13) ^ rotr(a, 22)) + ((a & b) ^ (a & c) ^ (b & c))) & M
          hh, g, f, e, d, c, b, a = g, f, e, (d + t1) & M, c, b, a, (t1 + t2) & M
        end
        h = h.zip([a, b, c, d, e, f, g, hh]).map { |x, y| (x + y) & M }
      end
      h.pack('N*')
    end

    def self.rotr(x, n)
      ((x >> n) | (x << (32 - n))) & M
    end
  end
end

DraftInstall.look
