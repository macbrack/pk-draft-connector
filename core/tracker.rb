# Draft tracker: sends the player's party, boxes and trainer card to the draft bot (macbrack/poke-drafter, `/caught`)
# whenever they change, as JSON straight to the bot's own address or, from a link file made before the bot had one,
# through its Discord webhook (the contract: poke-drafter docs/game-sync-spec.md). Every roster names the bot's
# current address, signed with the link's code (`learn`): a game linked through Discord moves there by itself, and
# every game follows the bot to a new address, each falling back to the way its link file names while the address
# can't be reached.
#
# Off unless the game folder (next to the .exe) has a link file the bot's `/gamelink` hands out
# (`draft_link*.json`: {"url": "...", "webhook": "...", "trainer": "...", "code": "..."}, with "url" or "webhook" or
# both: "url" wins). The code (and the webhook URL) are secrets, so they only ever live in that file, never in this
# repo. A link belongs to one playthrough: the first time the player
# saves after a new link file arrives, the playthrough they saved claims it by its trainer ID (fixed at new game,
# shared by every save of that run), noted in `draft_claims.txt`. Saving, not loading, so a player with many saves
# can look through them without one taking the link. Until then, and in any other playthrough, nothing is sent.
# Several link files can sit side by side (two players, or one in two drafts), each claimed by its own save. A new
# /gamelink has a new code, so it waits for a save again; a save that already has a link moves to a newer one from
# another draft (relinked into a new draft), never to another trainer's in its own. Each game's adapter calls `saved`
# after a save succeeds.
#
# A link nobody has claimed yet is announced in game, once per launch, so the player knows to save (`tell_unclaimed`).
#
# Each post also carries the fair play watch's report (core/watch.rb, `watch`), which is trimmed once the post is
# accepted.
#
# What the game holds comes from its adapter (DraftGame, one per game): the party and boxes, the badges and the
# trainer card as the game draws it, for the bot's Trainer info and its badge level cap.
#
# The first look of a launch (and of a newly claimed link) posts at once too, so the bot knows the player is
# playing without waiting for anything to hold still.
#
# On the overworld (Scene_Map#update) it looks every couple of seconds. Once a change has held still for one more
# look, it posts the whole lot on a background thread, so the game never waits on the network. Some posts can't wait
# (DraftTracker.now): a save is posted as it's made and the debug menu as it closes, wherever the player is, and the
# fair play watch's other news (anything an admin should hear of) at the next overworld look, without the wait. Money, Pokedex and
# play time change all the time, so they ride along without starting a post. A failed post (offline, Discord down)
# is retried a minute later with whatever the boxes hold then, so nothing is lost and no backlog builds up. Skipped
# while the player is playing as another character (DraftGame.other_character?).
module DraftTracker
  LINK_FILES = 'draft_link*.json'   # the bot names them draft_link-<trainer>.json; older ones draft_link.json
  CLAIMS_FILE = 'draft_claims.txt'  # one "<code> <trainer ID>" line per claimed link
  ADDRESS_FILE = 'draft_address.txt' # the bot's address each link learnt from its roster (`learn`)
  ADDRESS_PREFIX = 'draft-address v1 '
  ADDRESS_KEEP = 8           # addresses kept on disk (one per link in use)
  CHECK_EVERY = 120          # map frames between looks (about 3 s at 40 fps)
  MIN_GAP = 15               # seconds between posts
  RETRY_AFTER = 60           # seconds after a failed post
  MAX_SPRITE = 100_000       # bytes; a trainer sprite is a few KB, anything far bigger isn't sent
  PNG = "\x89PNG".b

  @frames = 0
  @sent = nil                # fingerprint of the last post the bot (or Discord) accepted
  @pending = nil             # fingerprint seen on the last look, waiting to hold still
  @last_post = 0
  @thread = nil
  @link = nil
  @link_stamp = nil          # what `link` was last worked out from (cleared with it: an F12 reset loads this again)
  @session_claims ||= {}     # claims taken this session, kept for when draft_claims.txt can't be written (and over
                             # an F12 reset, which loads this file again but is the same session)
  @told_unclaimed ||= {}     # link codes the player was told are waiting for a save (kept over an F12 reset)
  @urgent = false            # post at the first chance, without waiting for things to hold still (DraftTracker.now)
  @addresses = nil           # {link key => [address, signature]} learnt from rosters, read from ADDRESS_FILE once

  class << self
    attr_accessor :sent, :pending, :last_post, :thread, :off, :urgent

    # Called once per map frame: only counts, unless it's time to look.
    def tick
      return if @off
      @frames += 1
      return if @frames < CHECK_EVERY && !(@urgent && !busy?)
      @frames = 0
      DraftDeaths.settle
      look
      tell_unclaimed
    rescue StandardError => e
      # a tracker fault must never stop the game: switch off for this session (so it never raises twice)
      @off = true
      echoln("Draft tracker switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # A post that's urgent (DraftTracker.now, or the watch noted something an admin should hear of at once) skips
    # the gap and the wait to hold still; one already on its way keeps it waiting for the next frame.
    def look(now = Time.now.to_i)
      return if busy?
      urgent = @urgent
      @urgent = false
      return if !urgent && now - @last_post < MIN_GAP
      return if DraftGame.other_character?
      link = self.link
      return if link.nil?
      mons = collect
      return if mons.nil?
      DraftWatch.look(link, DraftGame.held)
      urgent = DraftWatch.urgent? || urgent || (@sent.nil? && @pending.nil?)   # a launch's first look: the bot hears at once
      fp = [mons, DraftWatch.fingerprint].hash
      return if fp == @sent
      if fp != @pending && !urgent   # changed since the last look: wait for it to hold still
        @pending = fp
        return
      end
      post(link, mons, fp, now, urgent)
    end

    # Posts now, wherever the player is (a menu, the save screen), not at the next overworld look: after a save, and
    # as the debug menu closes, so the bot hears of it at once. A post already on its way
    # leaves it to the next overworld frame. Never raises into the game.
    def now
      return if @off
      @urgent = true
      look
    rescue StandardError => e
      @off = true
      echoln("Draft tracker switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # A link file is in the folder but no save has claimed it, and this playthrough has no link: nothing syncs until
    # the player saves, so say so once per launch (per link) on a quiet overworld. A player who relinks and plays on
    # without saving would otherwise never know why the bot sees nothing.
    def tell_unclaimed
      return unless DraftGame.ready? && DraftUpdate.quiet?
      id = DraftGame.player_id
      return if id.nil? || link
      claims = @session_claims.merge(read_claims(links))
      codes = links.map { |l| l['code'] }.reject { |c| claims.key?(c) || @told_unclaimed[c] }
      return if codes.empty?
      codes.each { |c| @told_unclaimed[c] = true }
      DraftUpdate.say(_INTL('Draft link found. Save the game once to link this playthrough to the draft bot.'))
    end

    def busy?
      !@thread.nil? && @thread.alive?
    end

    # The link of the playthrough that's loaded, nil when it has none. Looked up again whenever the save, the link
    # files or the claims change: a new /gamelink file or webhook takes effect without a restart, and everything is
    # sent again with the new code.
    def link
      id = DraftGame.player_id
      files = Dir.glob(LINK_FILES).sort
      stamp = [id, files.map { |f| [f, mtime(f)] }, mtime(CLAIMS_FILE)]
      return @link if stamp == @link_stamp
      @link_stamp = stamp
      found = id.nil? ? nil : claim(id, links(files))
      @sent = nil unless found == @link
      @link = found
    end

    # The player just saved: the playthrough they saved claims the newest link file nobody has claimed, if it has
    # none yet. The next look sends with it. Runs on the game's thread right after the save, so it never raises.
    def saved
      id = DraftGame.player_id
      claim(id, links, true) unless id.nil?
      @link_stamp = nil
      DraftRoster.look   # the new link's roster is read now, so the marks are there as the save ends
      DraftGifts.saved   # the prizes this save now keeps are told to the bot (core/gifts.rb)
      now
    rescue StandardError
      nil
    end

    def links(files = Dir.glob(LINK_FILES).sort)
      current(files.map { |f| read_link(f) }.compact)
    end

    # The newest link file of each trainer in each draft: a new /gamelink makes the older ones dead, whatever their
    # names (the bot's older draft_link.json, which has no "draft", or a browser's "draft_link-aby (1).json").
    def current(links)
      links.group_by { |l| [l['trainer'], l['draft'] || 'live'] }.values.map { |same| same.max_by { |l| l['mtime'] } }
    end

    # This playthrough's link: the newest it claimed. Right after a save (`take`) it claims the newest link file no
    # save has claimed, if it holds none, or if that file is newer and from another draft (the player relinked into
    # a new draft); never another trainer's in its own draft, which is someone else's on a shared PC. A link it
    # moved from stays claimed, so no other save picks it up. Claims of links whose files are gone are dropped.
    def claim(id, links, take = false)
      claims = @session_claims.merge(read_claims(links)).select { |code, _| links.any? { |l| l['code'] == code } }
      mine = links.select { |l| claims[l['code']] == id }.max_by { |l| l['mtime'].to_f }
      return mine unless take
      draft = ->(l) { l['draft'] || 'live' }
      fresh = links.reject { |l| claims.key?(l['code']) }
      fresh = fresh.select { |l| l['mtime'].to_f > mine['mtime'].to_f && draft.(l) != draft.(mine) } if mine
      fresh = fresh.max_by { |l| l['mtime'].to_f }
      return mine if fresh.nil?
      claims[fresh['code']] = id
      @session_claims[fresh['code']] = id
      write_claims(claims, links)
      fresh
    end

    def read_link(file)
      fields = {}
      File.read(file).scan(/"(\w+)"\s*:\s*"((?:[^"\\]|\\.)*)"/) { |k, v| fields[k] = v.gsub(/\\(.)/, '\1') }
      fields.delete('url') unless fields['url'].to_s.match?(%r{\Ahttps://[^\s/?#]+[^\s?#]*\z})
      fields.delete('webhook') unless fields['webhook'].to_s.start_with?('https://')
      return nil unless (fields['url'] || fields['webhook']) && fields['code'].to_s.match?(/\A\S+\z/)
      fields.merge('mtime' => mtime(file))
    rescue StandardError
      nil   # removed between the listing and the read, or not text (a broken download): skipped, never a fault
    end

    # The claims on disk that hold: a line is "<code> <trainer ID> <signature>", signed with that link's secret
    # (DraftRoster.sign), so a line edited by hand or one of a link that's gone is ignored (the player's next save
    # claims again). A file from before signing (every line has two fields) is taken once and written back signed, so
    # an update never asks anyone to link again.
    def read_claims(links)
      return {} unless File.exist?(CLAIMS_FILE)
      lines = File.read(CLAIMS_FILE).lines.map(&:split).select { |l| l.length >= 2 && l[1].match?(/\A\d+\z/) }
      legacy = !lines.empty? && lines.all? { |l| l.length == 2 }
      claims = lines.select { |code, id, sig| (link = links.find { |l| l['code'] == code }) &&
                                              (legacy || sig == claim_sig(link, code, id)) }
                    .to_h { |code, id, _| [code, id.to_i] }
      write_claims(claims, links) if legacy
      claims
    rescue StandardError
      {}   # unreadable: claims start again, and the next save claims afresh
    end

    def write_claims(claims, links)
      lines = claims.filter_map do |code, id|
        link = links.find { |l| l['code'] == code }
        "#{code} #{id} #{claim_sig(link, code, id)}\n" if link
      end
      File.write("#{CLAIMS_FILE}.tmp", lines.join)
      File.rename("#{CLAIMS_FILE}.tmp", CLAIMS_FILE)
    rescue SystemCallError
      nil   # a read-only folder: the claim holds for this session
    end

    def claim_sig(link, code, id)
      DraftRoster.sign(link, "claim:#{code}", id.to_s)
    end

    def mtime(file)
      File.exist?(file) ? File.mtime(file) : nil
    rescue StandardError
      nil
    end

    # [party, boxes, badges, sprite file, champion, deaths, pc, learn]: each Pokemon as [dex number, species, form,
    # level, knockouts (core/kills.rb), shiny], eggs left out; the party's with how each looks on a stream (`shown`)
    # and who it is and its set (`set_of`), a boxed one's with its box and slot, then the Pokemon itself and its held
    # item, whose set the post reads (`payload`, `boxed_set`); the indexes of the badges earned; the player's trainer
    # sprite (it changes with the outfit); whether they have beaten the Champion; their death tally ([party wipes,
    # trainer battle resets, wild resets], core/deaths.rb); the boxes as [index, name, size] (spec section 2's `pc`,
    # for the box on a stream); what the player can teach now (`learnable`, spec section 2's `learn`). This runs every
    # few seconds over a PC that can hold hundreds, so a boxed Pokemon is only read in detail when a post goes: in a
    # box only its held item can change (the PC gives and takes items), and that's in the fingerprint.
    def collect
      return nil unless DraftGame.ready?
      entries = ->(mons) { mons.reject { |p| DraftGame.egg?(p) }.map { |p| DraftGame.entry(p) << DraftKills.of(p) << DraftGame.shiny?(p) } }
      party = DraftGame.party.reject { |p| DraftGame.egg?(p) }
      pc = DraftGame.storage
      boxed = pc.flat_map do |i, _, _, mons|
        mons.map { |slot, p| entries.([p])[0] << { 'b' => i, 'p' => slot } << p << (p.item if p.respond_to?(:item)) }
      end
      [entries.(party).zip(party).map { |e, p| e << shown(p).merge(set_of(p) || {}) }, boxed, DraftGame.badges,
       DraftGame.sprite_file, DraftGame.champion?, DraftDeaths.counts, pc.map { |i, name, size, _| [i, name, size] },
       learnable]
    end

    # A game's PC boxes, given as [box, index] pairs, as `DraftGame.storage` gives them: [index, name, size,
    # [[slot, Pokemon]...]], empty slots and eggs left out. A box without a name is called "Box <n>", as the games do.
    def box_list(boxes)
      boxes.map do |box, i|
        mons = box.pokemon.each_with_index.reject { |p, _| p.nil? || DraftGame.egg?(p) }.map { |p, slot| [slot, p] }
        name = box.respond_to?(:name) ? box.name.to_s : ''
        [i, name.empty? ? "Box #{i + 1}" : name, box.pokemon.length, mons]
      end
    end

    SET = %w[pid item moves ability nature iv ev].freeze

    # Who a Pokemon is and its set (spec section 2: its personal ID, held item, moves, ability, nature, IVs and EVs):
    # a tournament's team lock-in compares the party's, and the bot weighs what every Pokemon knows. nil when the game
    # can't say who it is.
    def set_of(pkmn)
      detail = DraftGame.mon_detail(pkmn)
      detail['pid'] ? detail.slice(*SET) : nil
    rescue StandardError
      nil
    end

    # A boxed Pokemon's set (`set_of`) as the post's JSON writes it (`,"pid":...`; '' when the game can't say who
    # it is), read and written again only when what play changes about it (DraftGame.mon_digest, copied: the game
    # changes its IVs and EVs in place), its ability or its nature changed since the last post: writing hundreds of
    # sets is most of a post's cost. The sets of Pokemon no longer in the PC are dropped. `posting` starts a round.
    def boxed_set(pkmn)
      key = [DraftGame.mon_digest(pkmn).map { |v| v.is_a?(Array) || v.is_a?(Hash) ? v.dup : v },
             (pkmn.ability if pkmn.respond_to?(:ability)), (pkmn.nature if pkmn.respond_to?(:nature))]
      known = @sets_before && @sets_before[pkmn]
      json = known && known[0] == key ? known[1] : (set = set_of(pkmn)&.compact) && !set.empty? ? ",#{DraftWatch.json(set)[1..-2]}" : ''
      (@sets ||= {}.compare_by_identity)[pkmn] = [key, json]
      json
    rescue StandardError
      ''
    end

    def posting
      @sets_before, @sets = @sets || {}.compare_by_identity, {}.compare_by_identity
    end

    # What the player can teach their Pokemon now (spec section 2's `learn`): the moves of the TMs and HMs they hold
    # (`tms`), the move tutors they've unlocked (`tutors`), and `eggs` where the game's relearner teaches egg moves
    # now, each by the game's names; {} when the game can't say.
    def learnable
      DraftGame.learnable
    rescue StandardError
      {}
    end

    # How a party Pokemon looks on a stream overlay (spec section 2): its nickname and its HP and status now
    # (DraftWatch.vitals, as a won battle's team reads them). In the post's fingerprint, so the overlay keeps up after
    # a battle or a heal; {} when the game can't say.
    def shown(pkmn)
      { 'n' => (pkmn.name.to_s if pkmn.respond_to?(:name)) }.merge(DraftWatch.vitals(pkmn)).compact
    rescue StandardError
      {}
    end

    # The sprite as base64, read once per file; only a PNG (the bot takes no other kind, and a card it refuses
    # would cost the whole post).
    def sprite_data(file)
      return nil if file.nil? || !File.file?(file) || File.size(file) > MAX_SPRITE
      unless @sprite && @sprite[0] == file
        data = File.binread(file)
        @sprite = [file, data.start_with?(PNG) ? [data].pack('m0') : nil]
      end
      @sprite[1]
    end

    # The whole trainer card, read when posting: the game's numbers, the badges, the sprite and, once they have
    # beaten the Champion, `champion` (left out before, as the spec says), and the death tally (`wipes`, `resets`, `wild_resets`).
    def card(mons)
      wipes, resets, wild = mons[5]
      DraftGame.card.merge('badges' => mons[2], 'sprite' => sprite_data(mons[3]),
                           'champion' => (true if mons[4]), 'wipes' => wipes, 'resets' => resets,
                           'wild_resets' => wild).compact
    end

    # The post's JSON, with the fair play watch's report (DraftWatch.payload) and the bot's address this game follows
    # (`followed`), so /gamelinks can tell when every game has moved on from an old one.
    def payload(link, mons, watch)
      party, boxes = mons
      str = DraftHTTP.method(:json_str)
      posting
      mon = ->(m) do
        "{\"d\":#{m[0].to_i},\"s\":#{str.(m[1])},\"f\":#{m[2].to_i},\"l\":#{m[3].to_i}" \
          "#{m[4].to_i > 0 ? ",\"k\":#{m[4].to_i}" : ''}#{m[5] == true ? ',"shiny":true' : ''}" \
          "#{m[6].is_a?(Hash) && !m[6].compact.empty? ? ",#{DraftWatch.json(m[6].compact)[1..-2]}" : ''}" \
          "#{m[7] ? boxed_set(m[7]) : ''}}"
      end
      card = card(mons).map do |k, v|
        "#{str.(k)}:#{v.is_a?(Array) ? "[#{v.join(',')}]" : v.is_a?(String) ? str.(v) : v == true ? 'true' : v.to_i}"
      end
      "{\"v\":1,\"code\":#{str.(link['code'])},\"name\":#{str.(DraftGame.trainer_name)}," \
        "\"badges\":#{DraftGame.badge_count.to_i},\"party\":[#{party.map(&mon).join(',')}]," \
        "\"boxes\":[#{boxes.map(&mon).join(',')}]," \
        "\"pc\":[#{(mons[6] || []).map { |i, name, size| "{\"i\":#{i.to_i},\"name\":#{str.(name)},\"size\":#{size.to_i}}" }.join(',')}]," \
        "\"card\":{#{card.join(',')}},\"watch\":#{DraftWatch.json(watch)}" \
        "#{(teach = mons[7]).is_a?(Hash) && !teach.empty? ? ",\"learn\":#{DraftWatch.json(teach)}" : ''}" \
        "#{(follow = followed(link)) ? ",\"address\":#{str.(follow)}" : ''}}"
    end

    # Where a link sends `what` (`sync`, `roster`, `package`) straight to the bot, in the order to try them: the
    # address the bot last gave in a roster (`learn`), then the link file's own `url`. None for a link file made
    # before the bot had an address that hasn't learnt one yet: it goes through the webhook.
    def endpoints(link, what)
      return [] if link.nil?
      [address(link), link['url']].compact.map { |u| u.sub(%r{/+\z}, '') }.uniq.map { |u| "#{u}/v1/#{what}" }
    end

    # The bot's address this link tries first, without a trailing slash; nil for one that goes through the webhook.
    def followed(link)
      endpoints(link, '').first&.delete_suffix('/v1/')
    end

    # The bot's answer to `what` from the first of its addresses that gives one (`the_bots?`; background thread),
    # nil when none did (or the link has none): the caller then goes through the webhook, and the next try starts
    # again with the newest address.
    def deliver(link, what, body, type)
      endpoints(link, what).each do |url|
        answer = DraftHTTP.post(url, body, type)
        return answer if the_bots?(what, answer)
      end
      nil
    end

    # Whether an answer is the bot's: a roster for a sync or a roster read, a package for a package. Anything else
    # (another program behind the address, a proxy's error page) is no answer, so a post isn't taken as accepted and
    # the game goes its other way.
    def the_bots?(what, answer)
      return false unless answer.is_a?(String)
      answer.start_with?(what == 'package' ? DraftInstall::MAGIC : DraftRoster::PREFIX)
    end

    # The bot's address in a roster it sent for `link` (its own lines, or a roster message's JSON), kept for the
    # link when its signature is the one the link's code gives (an HMAC-SHA256 of the line, keyed with the code): so
    # a game linked through Discord moves to the bot's address by itself, and every game follows the bot to a new
    # one, with no new link file. Anyone holding the webhook can edit a roster message, but not sign as the bot
    # without the code. A roster without the line keeps the address there was. Background thread; never raises.
    def learn(link, body)
      m = body.to_s.match(%r{(?:^|"description"\s*:\s*")#{Regexp.escape(ADDRESS_PREFIX)}(https://[^\s/?#"]+[^\s?#"]*) ([0-9a-f]{64})(?:"|\r?$)})
      return if m.nil? || link.nil? || !signed?(link, m[1], m[2]) || address(link) == m[1]
      @addresses = addresses.reject { |k, _| k == address_key(link) }.to_a.last(ADDRESS_KEEP - 1)
                            .push([address_key(link), [m[1], m[2]]]).to_h
      File.write("#{ADDRESS_FILE}.tmp", @addresses.map { |k, (url, sig)| "#{k} #{url} #{sig}\n" }.join)
      File.rename("#{ADDRESS_FILE}.tmp", ADDRESS_FILE)
    rescue StandardError
      nil   # a read-only folder: the address holds for this session
    end

    # The address `link` learnt (`learn`), nil when it has none. The file is only a copy: a line whose signature
    # isn't the link's (edited by hand) is ignored.
    def address(link)
      url, sig = addresses[address_key(link)]
      url && signed?(link, url, sig) ? url : nil
    end

    def addresses
      @addresses ||= File.exist?(ADDRESS_FILE) ? read_addresses : {}
    end

    def read_addresses
      File.read(ADDRESS_FILE, encoding: 'utf-8').scrub('').lines.map(&:split).select { |l| l.length == 3 }
          .to_h { |k, url, sig| [k, [url, sig]] }
    rescue StandardError
      {}
    end

    # A link's addresses are kept by a digest of its code, so the file never holds the code itself.
    def address_key(link)
      DraftRoster.fnv64("address:#{link['code']}")
    end

    def signed?(link, url, sig)
      signed_line?(link, "#{ADDRESS_PREFIX}#{url}", sig)
    end

    # Whether `sig` is the signature the link's code gives a roster line (`line`, everything before the signature):
    # HMAC-SHA256 keyed with the code, in lowercase hex, compared in constant time.
    def signed_line?(link, line, sig)
      return false if link.nil?
      want = hmac_sha256(link['code'].to_s, line).unpack1('H*')
      sig.is_a?(String) && sig.bytesize == want.bytesize && sig.bytes.zip(want.bytes).sum { |a, b| a ^ b }.zero?
    end

    # HMAC-SHA256 (RFC 2104) with the SHA-256 every engine has (DraftInstall.sha256).
    def hmac_sha256(key, data)
      key = DraftInstall.sha256(key.b) if key.bytesize > 64
      key = key.b.ljust(64, "\0".b)
      inner = DraftInstall.sha256(key.bytes.map { |b| (b ^ 0x36).chr }.join.b + data.b)
      DraftInstall.sha256(key.bytes.map { |b| (b ^ 0x5c).chr }.join.b + inner)
    end

    # The file and its name: gzipped when the engine has Zlib and the client sends binary, plain JSON otherwise
    # (the bot takes both).
    def file_for(json)
      if DraftHTTP.binary? && defined?(Zlib) && Zlib.respond_to?(:gzip)
        return [Zlib.gzip(json), 'pc.json.gz', 'application/gzip']
      end
      [json, 'pc.json', 'application/json']
    end

    # An urgent post leaves the gap before the next routine one as it was: it's on top of them, not one of them.
    def post(link, mons, fp, now, urgent = false)
      @last_post = now unless urgent
      watch, events, sent, led = DraftWatch.payload
      body, name, type = file_for(payload(link, mons, watch))
      note = "#{link['trainer']}: #{mons[0].length} in the party, #{mons[1].length} in the boxes"
      @thread = Thread.new do
        roster = deliver(link, 'sync', body, type)
        answer = roster || (link['webhook'] && DraftHTTP.post_file(link['webhook'], note, body, name, type))
        if answer
          DraftWatch.acked(events, sent, led)
          @sent = fp
          DraftRoster.take(link, roster) if roster   # the bot answers with the roster: no read needed for a while
        else
          @last_post = now + RETRY_AFTER - MIN_GAP   # the next try waits a minute
        end
      rescue StandardError, ScriptError
        nil   # an exception that escapes a thread stops the game with $DEBUG on
      end
    end
  end
end

DraftHook.around('Scene_Map', :update, :tracker) do |game|
  game.call
  DraftTracker.tick
end
