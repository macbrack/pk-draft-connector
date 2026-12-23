# Direct sync (poke-drafter docs/game-sync-spec.md, "Direct"): a link file with the bot's own address ("url") sends the
# party and boxes there and reads the roster, the requirement, the offer and the update package from it, each a POST
# carrying the link's code; a link file with only a webhook keeps the Discord way. Shown on Reborn's build.
require_relative 'support/reborn'
require 'json'
require 'net/http'
require 'openssl'
require 'tmpdir'
require 'zlib'

H = DraftHTTP
R = DraftRoster
T = DraftTracker
I = DraftInstall
U = DraftUpdate
ADDRESS = 'https://bot.example.ts.net/draft-sync'

def roster_text(ids)
  bits = Array.new((ids.max || 0) / 8 + 1, 0)
  ids.each { |n| bits[n >> 3] |= 1 << (n & 7) }
  R::PREFIX + [bits.pack('C*')].pack('m0').tr('+/', '-_')
end

# --- the client -------------------------------------------------------------------------------------------------
sent = nil
answer = nil
Net::HTTP.class_eval { define_method(:request) { |req, *a| sent = req; answer.call } }
ok_with = lambda do |body|
  lambda do
    res = Net::HTTPOK.new('1.1', '200', 'OK')
    res.instance_variable_set(:@read, true)
    res.instance_variable_set(:@body, body)
    res
  end
end
H.client = :net_http
answer = ok_with.(roster_text([25]))
got = H.post("#{ADDRESS}/v1/roster", 'c0de', 'text/plain')
check("Net::HTTP posts the body and gives the answer's", got == roster_text([25]) && sent.is_a?(Net::HTTP::Post) &&
      sent.path == '/draft-sync/v1/roster' && sent['Content-Type'] == 'text/plain' && sent.body == 'c0de')
answer = -> { Net::HTTPUnauthorized.new('1.1', '401', 'Unauthorized') }
check("a refusal is nil", H.post("#{ADDRESS}/v1/roster", 'nope', 'text/plain').nil?)
answer = -> { raise SocketError, 'offline' }
check("offline is nil, not a raise", H.post("#{ADDRESS}/v1/roster", 'c0de', 'text/plain').nil?)

module HTTPLite
  class << self
    attr_accessor :calls, :answer
    def post_body(url, body, type) calls << [url, body, type]; answer.call end
  end
end
HTTPLite.calls = []
HTTPLite.answer = -> { { status: 200, body: 'ok' } }
H.client = :httplite
check("HTTPLite posts the same text", H.post("#{ADDRESS}/v1/sync", '{"v":1}', 'application/json') == 'ok' &&
      HTTPLite.calls.last == ["#{ADDRESS}/v1/sync", '{"v":1}', 'application/json'])
HTTPLite.answer = -> { { status: 429, body: 'too many' } }
check("HTTPLite: a refusal is nil", H.post("#{ADDRESS}/v1/sync", '{}', 'application/json').nil?)
H.client = :net_http

# --- link files -------------------------------------------------------------------------------------------------
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    File.write('draft_link-a.json', %({"url": "#{ADDRESS}", "trainer": "A", "code": "c1"}))
    File.write('draft_link-b.json', %({"url": "#{ADDRESS}/", "webhook": "https://discord.com/api/webhooks/1/x", ) +
                                    %("trainer": "B", "code": "c2", "roster": "555"}))
    File.write('draft_link-c.json', '{"url": "http://plain.example/x", "trainer": "C", "code": "c3"}')
    File.write('draft_link-d.json', '{"url": "http://plain.example/x", "webhook": "https://discord.com/api/webhooks/1/x", ' \
                                    '"trainer": "D", "code": "c4"}')
    links = T.links.to_h { |l| [l['trainer'], l] }
    check("a link file with only the bot's address is a link", links['A'] && links['A']['url'] == ADDRESS)
    check("one without TLS is no address: with nothing else it's no link, with a webhook it goes that way",
          !links.key?('C') && links['D'] && links['D']['url'].nil?)
    check("each link's endpoints are under its address, a trailing slash or not",
          T.endpoints(links['A'], 'sync') == ["#{ADDRESS}/v1/sync"] &&
            T.endpoints(links['B'], 'roster') == ["#{ADDRESS}/v1/roster"] && T.endpoints(links['D'], 'sync').empty?)
    check("a direct link's roster is kept under a key of its own; one naming a message keeps the message's",
          R.key(links['A']).match?(/\Ad\h{16}\z/) && R.key(links['B']) == '555' && R.key(links['D']).nil? &&
            R.key(links['A']) != R.key(links['A'].merge('code' => 'other')) && !R.key(links['A']).include?('c1'))
  end
end

# --- the roster -------------------------------------------------------------------------------------------------
posted = []
H.define_singleton_method(:post) { |url, body, type| posted << [url, body, type]; @answer }
def H.answer=(v) @answer = v end
H.define_singleton_method(:get) { |url| raise "the webhook was read: #{url}" }
link = nil
T.singleton_class.send(:define_method, :link) { link }
look = ->(now) { R.look(now); R.thread&.join }

Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    link = { 'url' => ADDRESS, 'code' => 'c0de', 'mtime' => Time.now }
    R.roster_id = nil; R.bits = nil; R.next_read = 0
    H.answer = "#{roster_text([1, 25])}\ndraft-update v1 9.0.0 1700000000\ndraft-connector v1 9.0.0 package\n"
    look.(1000)
    check("the roster is asked of the bot with the link's code, never through Discord",
          posted == [["#{ADDRESS}/v1/roster", 'c0de', 'text/plain']] && R.drafted?(25) && !R.drafted?(19))
    check("with the requirement and the offer on the lines after it",
          U.need == ['9.0.0', 1_700_000_000] && I.offer == ['9.0.0', 'package', 'c0de'])
    id = R.key(link)
    check("kept on disk under the link's key, signed with its code",
          File.read(R::CACHE_FILE) == "#{id}\n#{roster_text([1, 25])}\n#{R.sign(link, id, roster_text([1, 25]))}\n" &&
            R.load_cache(id, link) == [R.bits, {}] && R.load_cache(id, link.merge('code' => 'x')).nil?)
    check("and in draft_update.txt, read back after a restart", U.cached(link)[id] == ['9.0.0', 1_700_000_000])
    check("the fair play report names the roster by its key, never the code",
          R.report(1000)['id'] == id && !R.report(1000).to_s.include?('c0de'))
    look.(1000 + R::READ_EVERY - 1)
    check("not asked again within a minute", posted.length == 1)

    check("a sync's answer is a roster read too: the next read waits a minute from it",
          R.take(link, "#{roster_text([19])}\n", 1030) && R.drafted?(19) && !R.drafted?(25) &&
            R.next_read == 1030 + R::READ_EVERY)
    check("an answer for a link no longer in use is left alone",
          !R.take(link.merge('code' => 'gone'), roster_text([7]), 1031) && R.drafted?(19))
    check("so is one that isn't a roster", !R.take(link, 'unknown link', 1032) && !R.take(link, nil, 1032))
    H.answer = roster_text([4])
    look.(1030 + R::READ_EVERY)
    check("the requirement is dropped once the bot no longer sends one", R.drafted?(4) && U.need.nil?)
    H.answer = "#{roster_text([26])}\ndraft-forms v1 26:1\n"
    look.(1030 + 2 * R::READ_EVERY)
    check("the forms line follows the roster", R.drafted?(26, 0) && !R.drafted?(26, 1) &&
          R.load_cache(id, link) == [R.bits, R.forms])
  end
end

# --- sending ----------------------------------------------------------------------------------------------------
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    link = { 'url' => ADDRESS, 'code' => 'c0de', 'trainer' => 'Aby', 'mtime' => Time.now }
    R.roster_id = R.key(link)
    posted.clear
    files = []
    H.define_singleton_method(:post_file) { |*a| files << a; true }
    H.answer = "#{roster_text([1, 150])}\n"
    # the payload itself is test_tracker.rb's: here only where it goes and what comes back
    T.define_singleton_method(:payload) { |l, mons, _w| %({"v":1,"code":"#{l['code']}","party":[{"d":#{mons[0][0][0]}}]}) }
    DraftWatch.define_singleton_method(:payload) { [nil, [], 0, nil] }
    DraftWatch.define_singleton_method(:acked) { |*| nil }
    T.post(link, [[[1, 'BULBASAUR', 0, 5]], [], [], nil, false, [0, 0, 0]], 'fp', 2000)
    T.thread&.join
    url, body, type = posted.last
    data = JSON.parse(type == 'application/gzip' ? Zlib.gunzip(body) : body)
    check("the party and boxes go to the bot's address, not the webhook",
          files.empty? && url == "#{ADDRESS}/v1/sync" && data['code'] == 'c0de' && data['party'][0]['d'] == 1)
    check("gzipped where the engine can, the type saying so", type == 'application/gzip' && body.b.start_with?("\x1F\x8B".b))
    check("its answer is taken as the roster", T.sent == 'fp' && R.drafted?(150))
    H.answer = nil
    T.sent = nil
    T.post(link, [[[4, 'CHARMANDER', 0, 5]], [], [], nil, false, [0, 0, 0]], 'fp2', 3000)
    T.thread&.join
    check("a refused post is tried again a minute later", T.sent.nil? && T.last_post == 3000 + T::RETRY_AFTER - T::MIN_GAP)
  end
end

# --- the update package -----------------------------------------------------------------------------------------
KEY = OpenSSL::PKey::RSA.new(2048)
I.send(:remove_const, :KEY_N)
I.const_set(:KEY_N, KEY.n.to_i)
DraftGame.define_singleton_method(:connector_version) { '1.15.0' }
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    pkg = Dir.mktmpdir do |tmp|
      FileUtils.mkdir_p(File.join(tmp, 'patch/Mods'))
      File.write(File.join(tmp, 'patch/Mods/zzzz_draft_connector.rb'), "# new\n")
      package(tmp, 'reborn', '1.16.0', KEY)
    end
    File.write('draft_link-aby.json', %({"url": "#{ADDRESS}", "trainer": "Aby", "code": "c0de"}))
    posted.clear
    H.answer = pkg
    got = I.fetch(['1.16.0', 'package', 'c0de'])
    check("the package is asked of the bot with the link's code and this game",
          posted == [["#{ADDRESS}/v1/package", "c0de\nreborn", 'text/plain']] &&
            got == [['patch/Mods/zzzz_draft_connector.rb', "# new\n"]], got.inspect[0, 200])
    H.answer = nil
    check("no answer is a failed download, nothing changed", I.fetch(['1.16.0', 'package', 'c0de']) == :download)
    I.offer = nil
    I.save_cache(['1.16.0', 'package', 'c0de'])
    check("an offer from the bot's address is kept for the next session", I.cached == ['1.16.0', 'package', 'c0de'])
    check("the offer and the requirement are read from the bot's lines and still from a roster message's JSON",
          I.parse("draft-roster v1 AA==\ndraft-connector v1 1.16.0 package\n") == ['1.16.0', 'package'] &&
            I.parse('{"embeds":[{"description":"draft-connector v1 1.16.0 777"}]}') == ['1.16.0', '777'] &&
            U.parse("draft-roster v1 AA==\r\ndraft-update v1 1.16.0 99\r\n") == ['1.16.0', 99] &&
            U.parse('{"embeds":[{"description":"draft-update v1 1.16.0 99"}]}') == ['1.16.0', 99] &&
            I.parse("draft-roster v1 AA==\nxdraft-connector v1 1.16.0 package").nil?)
  end
end

# --- moving to the bot's address by itself (spec section 7, "The bot's address") --------------------------------
HOOK = 'https://discord.com/api/webhooks/1/x'
MOVED = 'https://draft.example.com/sync'
signed = ->(code, url) { "draft-address v1 #{url} #{OpenSSL::HMAC.hexdigest('SHA256', code, "draft-address v1 #{url}")}" }
check("HMAC-SHA256 as OpenSSL's, a long key included",
      T.hmac_sha256('c0de', 'x').unpack1('H*') == OpenSSL::HMAC.hexdigest('SHA256', 'c0de', 'x') &&
        T.hmac_sha256('k' * 100, 'x').unpack1('H*') == OpenSSL::HMAC.hexdigest('SHA256', 'k' * 100, 'x'))
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    T.instance_variable_set(:@addresses, nil)
    link = { 'webhook' => HOOK, 'roster' => '555', 'code' => 'c0de', 'trainer' => 'Aby', 'mtime' => Time.now }
    R.roster_id = R.key(link)
    message = ->(line) { %({"content":"#{roster_text([25])}","embeds":[{"description":"#{line}"}]}) }
    R.take(link, message.(signed.('someone-elses-code', ADDRESS)))
    check("an address signed with another code is never taken (anyone with the webhook can edit the message)",
          T.address(link).nil? && T.endpoints(link, 'sync').empty? && !File.exist?(T::ADDRESS_FILE))
    R.take(link, message.(signed.('c0de', ADDRESS)))
    check("one signed with the link's own code is: the game moves to the bot's address",
          T.address(link) == ADDRESS && T.endpoints(link, 'sync') == ["#{ADDRESS}/v1/sync"] && R.drafted?(25))
    T.instance_variable_set(:@addresses, nil)
    check("kept on disk, without the code, for the next launch",
          T.address(link) == ADDRESS && !File.read(T::ADDRESS_FILE).include?('c0de'))
    File.write(T::ADDRESS_FILE, File.read(T::ADDRESS_FILE).sub(ADDRESS, 'https://evil.example'))
    T.instance_variable_set(:@addresses, nil)
    check("an address edited on disk is ignored", T.address(link).nil?)
    R.take(link, message.(signed.('c0de', ADDRESS)))
    R.take(link, roster_text([25]))
    check("a roster without the line keeps the address there was", T.address(link) == ADDRESS)

    posted.clear
    files = []
    H.define_singleton_method(:post_file) { |*a| files << a; true }
    H.answer = "#{roster_text([1, 150])}\n"
    T.sent = nil
    T.post(link, [[[1, 'BULBASAUR', 0, 5]], [], [], nil, false, [0, 0, 0]], 'fp3', 4000)
    T.thread&.join
    check("a game linked through Discord then posts to the address, and takes its answer as the roster",
          posted.map(&:first) == ["#{ADDRESS}/v1/sync"] && files.empty? && T.sent == 'fp3' && R.drafted?(150))
    H.answer = nil
    T.post(link, [[[4, 'CHARMANDER', 0, 5]], [], [], nil, false, [0, 0, 0]], 'fp4', 5000)
    T.thread&.join
    check("with the address out of reach it posts through the webhook as before",
          posted.map(&:first).last == "#{ADDRESS}/v1/sync" && files.length == 1 && files[0][0] == HOOK && T.sent == 'fp4')
    read = []
    H.define_singleton_method(:get) { |url| read << url; message.(signed.('c0de', ADDRESS)) }
    check("and reads its roster from the message", R.fetch(link, '555') == message.(signed.('c0de', ADDRESS)) &&
          read == ["#{HOOK}/messages/555"])
    H.answer = "#{roster_text([7])}\n"
    read.clear
    check("while it's reachable the message is never read", R.fetch(link, '555') == "#{roster_text([7])}\n" && read.empty?)

    direct = { 'url' => ADDRESS, 'code' => 'd1rect', 'trainer' => 'Josh', 'mtime' => Time.now }
    R.roster_id = R.key(direct)
    R.take(direct, "#{roster_text([25])}\n#{signed.('d1rect', MOVED)}\n")
    check("a game linked to the address follows the bot to a new one, the old one kept to fall back on",
          T.endpoints(direct, 'roster') == ["#{MOVED}/v1/roster", "#{ADDRESS}/v1/roster"])
    posted.clear
    H.define_singleton_method(:post) { |url, body, type| posted << url; url.start_with?(ADDRESS) ? roster_text([1]) : nil }
    check("so a request the new address doesn't answer goes to the old one",
          T.deliver(direct, 'roster', 'd1rect', 'text/plain') == roster_text([1]) &&
            posted == ["#{MOVED}/v1/roster", "#{ADDRESS}/v1/roster"])
  end
end

# --- saying which address it follows ------------------------------------------------------------------------------
check("each post names the bot's address the game follows, none for a link that goes through the webhook",
      T.followed({ 'url' => "#{ADDRESS}/", 'code' => 'c' }) == ADDRESS &&
        T.followed({ 'webhook' => HOOK, 'code' => 'nothing-learnt' }).nil?)

# --- an answer that isn't the bot's -----------------------------------------------------------------------------
Dir.mktmpdir do |dir|
  Dir.chdir(dir) do
    link = { 'url' => ADDRESS, 'webhook' => HOOK, 'code' => 'c0de', 'trainer' => 'Aby', 'mtime' => Time.now }
    R.roster_id = R.key(link)
    posted.clear
    files = []
    H.define_singleton_method(:post) { |url, body, type| posted << url; '<html>another program</html>' }
    H.define_singleton_method(:post_file) { |*a| files << a; true }
    T.sent = nil
    T.post(link, [[[1, 'BULBASAUR', 0, 5]], [], [], nil, false, [0, 0, 0]], 'fp5', 6000)
    T.thread&.join
    check("a 200 that isn't the bot's (another program behind the address) is no answer: the post goes through Discord",
          posted == ["#{ADDRESS}/v1/sync"] && files.length == 1 && T.sent == 'fp5')
    check("nor is it taken as a roster or a package",
          T.deliver(link, 'roster', 'c0de', 'text/plain').nil? && T.deliver(link, 'package', "c0de\nreborn", 'text/plain').nil?)
  end
end
