# Draft roster: which species the player drafted, read back from the draft bot (macbrack/poke-drafter).
#
# The bot keeps a roster per linked trainer, brought up to date whenever their drafted families change. A link file
# with the bot's own address ("url", direct sync) asks the bot for it (DraftTracker.deliver, `roster`), and every
# post of the party and boxes is answered with it too (`take`). An older link file names a roster message in the bot's
# hidden channel ("roster") and reads it back through its webhook (Discord lets a webhook read its own messages),
# until a roster gives it the bot's address (DraftTracker.learn): it reads from there from then on, and from the
# message again whenever the address is out of reach.
# Either way on a background thread: on the overworld when the link changes, then every minute, and at once as the
# party or PC opens (`soon`). The last roster of each link is kept in `draft_roster.txt` next to the link files, so it
# holds offline and from the first battle after a restart. A link file with neither (made before rosters began)
# blocks nothing.
#
# The roster is `draft-roster v1 <url-safe base64>`: a bitset, bit n set when species id n (the dex number the
# tracker sends) is drafted. A pick is a whole family, so every stage, form and Mega is set. An empty roster (no picks
# yet, or a draft just started) blocks nothing: the draft hasn't reached this trainer.
#
# One species can be in two families of a draft (one that drafts regional forms on their own: Raichu in the Pichu
# family, Alolan Raichu in its own). The roster then comes with `draft-forms v1 <species>:<form>,...`, a line after it
# from the bot's own address, an embed on the roster message: the forms of species the bitset sets that are none of
# the trainer's families', which don't battle either. Kept with the roster, cache included.
#
# Each game's own file keeps undrafted Pokemon out of its battles and marks drafted ones; they ask `in_force?` and
# `drafted?` here.
module DraftRoster
  CACHE_FILE = 'draft_roster.txt'
  PREFIX = 'draft-roster v1 '
  FORMS_PREFIX = 'draft-forms v1 '
  CHECK_EVERY = 120          # map frames between looks (about 3 s at 40 fps)
  READ_EVERY = 60            # seconds between reads of the roster message, so a trade shows within a minute
  SOON_GAP = 15              # seconds at least between reads asked for at once (`soon`), to spare the bot's limits
  RETRY_AFTER = 60           # seconds after a read that failed (offline, the bot or Discord down)
  CACHE_KEEP = 8             # rosters kept on disk (one per link in use)
  UNCONFIRMED = 30 * 60      # seconds unconfirmed after which the bot flags a roster that differs from the draft's

  @frames = 0
  @looked = false            # whether the first frame of a launch has looked yet
  @read_at = nil             # when the roster was last read from the bot (not from the cache)
  @launched = Time.now.to_i
  @bits = nil                # the roster's bitset (a binary String), nil while there's none
  @forms = {}                # the forms the roster's line names, by `form_key`: another family's, kept out
  @roster_id = nil           # the roster the bitset came from: its message's id, or `key` of a direct link
  @next_read = 0
  @tried_at = 0              # when a read last started
  @thread = nil

  class << self
    attr_accessor :bits, :forms, :roster_id, :next_read, :thread, :off

    # Called once per map frame: only counts, unless it's time to look. The first frame of a launch looks at once, so
    # a save loaded with a link has its marks from the start (the cached roster) rather than a few seconds in.
    def tick
      return if @off
      @frames += 1
      return if @frames < CHECK_EVERY && @looked
      @looked = true
      @frames = 0
      look
    rescue StandardError => e
      @off = true   # a fault must never stop the game: switch off for this session, so it never raises twice
      echoln("Draft roster switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    def look(now = Time.now.to_i)
      link = DraftTracker.link
      id = key(link)
      if id != @roster_id   # a new /gamelink (or none): its own roster, the saved one if it's for this message
        @roster_id = id
        @bits, @forms = id ? load_cache(id, link) : nil
        @forms ||= {}
        @read_at = nil   # the new link's roster hasn't been read from the bot yet, whatever the last save's was
        DraftUpdate.load(id, link)
        DraftEggs.load(link) if defined?(DraftEggs)
        DraftLimits.load(link)
        @next_read = 0
      end
      return if id.nil? || busy? || now < @next_read
      @next_read = now + RETRY_AFTER   # until this read succeeds
      @tried_at = now
      @thread = Thread.new do
        take(link, fetch(link, id), now)
      rescue StandardError, ScriptError
        nil   # an exception that escapes a thread stops the game with $DEBUG on
      end
    end

    # The key the roster of a link is kept under (and reported by, `report`): the roster message it names, else for a
    # link with the bot's address one made from its code (the code itself stays out of the report). nil for a link
    # that has no roster to read.
    def key(link)
      return nil if link.nil?
      return link['roster'] if link['roster'].to_s.match?(/\A\d+\z/)
      link['url'] ? "d#{fnv64(link['code'].to_s)}" : nil
    end

    # The bot's answer with the roster (background thread): from its own address, else the roster message through
    # the webhook (a link file from before the bot had an address, or the address out of reach). nil when it couldn't
    # be read.
    def fetch(link, id)
      answer = DraftTracker.deliver(link, 'roster', link['code'].to_s, 'text/plain')
      return answer if answer || !link['webhook'] || !id.to_s.match?(/\A\d+\z/)
      DraftHTTP.get("#{link['webhook'].split('?').first.sub(%r{/+\z}, '')}/messages/#{id}")
    end

    # A roster the bot sent for `link` (background thread): a read's answer, or a direct sync's (core/tracker.rb). The
    # bot's address answers in lines (the roster, then the requirement, the offer and the address); a roster message
    # is Discord's JSON, whichever way the game read it. Kept when it's still the link in use, with what it says beside the roster. True when it was taken.
    def take(link, body, now = Time.now.to_i)
      id = key(link)
      return false if body.nil? || id.nil?
      body = body.to_s
      text = body.lstrip.start_with?('{') ? content(body) : body.lines.first.to_s.strip   # Discord's JSON, or lines
      bits = parse(text)
      return false unless bits && @roster_id == id
      forms = forms_line(body)
      @forms = parse_forms(forms)
      @bits = bits
      @read_at = Time.now.to_i
      save_cache(id, forms ? "#{text}\t#{forms}" : text, link)
      DraftTracker.learn(link, body)   # the bot's address, so the game moves to it (core/tracker.rb)
      DraftUpdate.read(id, body, link)   # the draft's required connector, beside the roster (core/update.rb)
      DraftInstall.read(body, link['code']) if defined?(DraftInstall)   # the newest, for the title menu
      DraftGifts.read(link, body)   # a tournament's prizes and the badge count it waits at (core/gifts.rb)
      DraftEggs.read(link, body) if defined?(DraftEggs)   # the trainer's egg picks, in a game with such eggs (core/eggs.rb)
      DraftLimits.read(link, body)   # the draft's limits on mod packs' settings (core/limits.rb)
      @next_read = now + READ_EVERY
      true
    end

    # The party or PC was opened (each game's marks.rb): read the roster now rather than at the next minute, so a
    # pick or trade just made shows, unless a read started in the last SOON_GAP seconds. Never raises.
    def soon(now = Time.now.to_i)
      return if @off || now - @tried_at < SOON_GAP
      @next_read = 0
      look(now)
    rescue StandardError
      nil
    end

    def busy?
      !@thread.nil? && @thread.alive?
    end

    # What the fair play watch reports of the roster in use (spec section 8, `roster`): a digest of its bitset (FNV-1a,
    # which every engine has), how long it has gone unconfirmed by the bot (since the last read, or since launch
    # while there's none), the roster it comes from (`key`) and the bitset itself, so the bot can say how a roster
    # that differs from the draft's differs, and whether it's an old one of the draft's or one edited on disk. nil
    # with no roster.
    def report(now = Time.now.to_i)
      return nil if @bits.nil?
      { 'digest' => digest(@bits), 'since' => [now - (@read_at || @launched), 0].max, 'id' => @roster_id,
        'bits' => [@bits].pack('m0').tr('+/', '-_') }
    end

    def digest(bits)
      hash = 0x811c9dc5
      bits.each_byte { |b| hash = ((hash ^ b) * 0x01000193) & 0xffffffff }
      format('%08x', hash)
    end

    # Whether the roster lets this species battle, in this form (nil: any): its bit, unless the roster names the form
    # as another family's. True when there's no roster or it's empty: nothing is blocked.
    def drafted?(dexnum, form = nil)
      return true unless blocking?
      return false unless dexnum.is_a?(Integer) && dexnum >= 0
      byte = @bits.getbyte(dexnum >> 3)
      return false if byte.nil? || byte[dexnum & 7] != 1
      form.nil? || @forms.empty? || !@forms[form_key(dexnum, form.to_i)]
    end

    def form_key(dexnum, form)
      (dexnum << 16) | (form & 0xffff)
    end

    def blocking?
      !@bits.nil? && @bits.each_byte.any? { |b| b != 0 }
    end

    # Whether the draft applies right now: a roster with picks, and the player is playing as themselves.
    def in_force?
      blocking? && !DraftGame.other_character?
    end

    # Whether battles keep anyone out right now: the draft in force, or this connector out of date past its hour
    # (core/update.rb), while the player is playing as themselves.
    def keeping?
      (blocking? || DraftUpdate.locked?) && !DraftGame.other_character?
    end

    # Whether the player's own Pokemon of this species and form may battle: drafted, and nothing waits on an update.
    def battles?(dexnum, form = nil)
      !DraftUpdate.locked? && drafted?(dexnum, form)
    end

    # Why a battle was lost at once with nobody to send out.
    def nobody_message
      need = DraftUpdate.need   # read once: the roster thread can replace it meanwhile
      now = Time.now.to_i
      return DraftUpdate.message(now, need) if DraftUpdate.locked?(now, need)
      _INTL("{1} has no drafted Pokémon that can battle!", $Trainer.name)
    end

    # The bitset of a roster message's content, nil for anything else (an old or unknown format keeps the last).
    def parse(text)
      return nil unless text.is_a?(String) && text.start_with?(PREFIX)
      b64 = text[PREFIX.length..].strip
      return nil unless b64.match?(/\A[A-Za-z0-9_-]*={0,2}\z/)
      b64.tr('-_', '+/').unpack1('m')
    end

    # The forms line in the bot's answer with the roster (its own lines, or an embed of a roster message's JSON), or
    # nil when it carries none.
    def forms_line(body)
      m = body.to_s.match(/(?:^|"description"\s*:\s*")(#{Regexp.escape(FORMS_PREFIX)}[\d:,]*)(?:"|\r?$)/)
      m && m[1]
    end

    # The forms a forms line names, by `form_key`; none for anything else.
    def parse_forms(text)
      return {} unless text.is_a?(String) && text.start_with?(FORMS_PREFIX)
      text[FORMS_PREFIX.length..].split(',').each_with_object({}) do |pair, out|
        d, f = pair.split(':', 2)
        out[form_key(d.to_i, f.to_i)] = true if d.to_s.match?(/\A\d+\z/) && f.to_s.match?(/\A\d+\z/)
      end
    end

    # The roster message's content from Discord's answer (the message as JSON), or nil.
    def content(body)
      m = body.match(/"content"\s*:\s*"((?:[^"\\]|\\.)*)"/)
      m && m[1].gsub(/\\(.)/, '\1')
    end

    # The cache: a roster key line (`key`: its message's id, or a direct link's), its content (a tab, then its forms
    # line, when it has one), then its signature, for the CACHE_KEEP rosters read last
    # (one per link file in use: several saves can each have their own). It's only a copy of what the bot holds, so a
    # damaged or edited file (a byte that isn't UTF-8) never stops the roster: what can't be read is read again from
    # the bot. The signature (`sign`) is made with the link's secret, so a roster edited by hand, or a cache from
    # before signing, is ignored the same way and reads again from the bot.
    def cached
      return {} unless File.exist?(CACHE_FILE)
      File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split("\n").each_slice(3)
          .select { |id, text, sig| id.to_s.match?(/\A\w+\z/) && text && sig }.to_h { |id, text, sig| [id, [text, sig]] }
    rescue StandardError
      {}
    end

    # [bitset, forms] of the roster kept for `id`, or nil. A roster with a forms line keeps it after a tab.
    def load_cache(id, link)
      text, sig = cached[id]
      return nil unless sig && sig == sign(link, id, text.to_s.strip)
      roster, forms = text.to_s.strip.split("\t", 2)
      bits = parse(roster)
      bits && [bits, parse_forms(forms)]
    end

    def save_cache(id, text, link)
      rosters = cached.reject { |k, _| k == id }.to_a.last(CACHE_KEEP - 1) << [id, [text, sign(link, id, text)]]
      File.write("#{CACHE_FILE}.tmp", rosters.map { |k, (t, sig)| "#{k}\n#{t}\n#{sig}\n" }.join)
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the roster still holds for this session
    end

    # A keyed 64-bit FNV-1a of the roster message's id and content, keyed with the link's secret: its webhook, or its
    # code for a link without one (direct sync). Pure Ruby, so every engine signs the same. It stops a hand edit of
    # the cache, not a player who reads this mod.
    def sign(link, id, text)
      fnv64("#{link && (link['webhook'] || link['code'])}\n#{id}\n#{text}")
    end

    def fnv64(str)
      hash = 0xcbf29ce484222325
      str.each_byte { |b| hash = ((hash ^ b) * 0x100000001b3) & 0xffffffffffffffff }
      format('%016x', hash)
    end
  end
end

DraftHook.around('Scene_Map', :update, :roster) do |game|
  game.call
  DraftRoster.tick
end
