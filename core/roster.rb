# Draft roster: which species the player drafted, read back from the draft bot (macbrack/poke-drafter).
#
# The bot keeps one roster message per linked trainer in its hidden channel and edits it whenever their drafted
# families change. The link file of the save that's loaded (DraftTracker.link: each playthrough claims its own)
# names that message as "roster"; this reads it back through the same webhook (Discord lets a webhook read its own
# messages), on a background thread: on the overworld when the link changes, then every minute, and at once as the
# party or PC opens (`soon`). The last roster of each link is kept in `draft_roster.txt` next to the link files, so it holds offline and from the first
# battle after a restart. A link file without "roster" (made before rosters began) blocks nothing.
#
# The roster is `draft-roster v1 <url-safe base64>`: a bitset, bit n set when species id n (the dex number the
# tracker sends) is drafted. A pick is a whole family, so every stage, form and Mega is set. An empty roster (no picks
# yet, or a draft just started) blocks nothing: the draft hasn't reached this trainer.
#
# Each game's own file keeps undrafted Pokemon out of its battles and marks drafted ones; they ask `in_force?` and
# `drafted?` here.
module DraftRoster
  CACHE_FILE = 'draft_roster.txt'
  PREFIX = 'draft-roster v1 '
  CHECK_EVERY = 120          # map frames between looks (about 3 s at 40 fps)
  READ_EVERY = 60            # seconds between reads of the roster message, so a trade shows within a minute
  SOON_GAP = 15              # seconds at least between reads asked for at once (`soon`), to spare Discord's limits
  RETRY_AFTER = 60           # seconds after a read that failed (offline, Discord down)
  CACHE_KEEP = 8             # rosters kept on disk (one per link in use)
  UNCONFIRMED = 30 * 60      # seconds unconfirmed after which the bot flags a roster that differs from the draft's

  @frames = 0
  @looked = false            # whether the first frame of a launch has looked yet
  @read_at = nil             # when the roster was last read from Discord (not from the cache)
  @launched = Time.now.to_i
  @bits = nil                # the roster's bitset (a binary String), nil while there's none
  @roster_id = nil           # the roster message the bitset came from
  @next_read = 0
  @tried_at = 0              # when a read last started
  @thread = nil

  class << self
    attr_accessor :bits, :roster_id, :next_read, :thread, :off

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
      id = link && link['roster'].to_s =~ /\A\d+\z/ ? link['roster'] : nil
      if id != @roster_id   # a new /gamelink (or none): its own roster, the saved one if it's for this message
        @roster_id = id
        @bits = id ? load_cache(id, link) : nil
        @read_at = nil   # the new link's roster hasn't been read from Discord yet, whatever the last save's was
        DraftUpdate.load(id, link)
        @next_read = 0
      end
      return if id.nil? || busy? || now < @next_read
      @next_read = now + RETRY_AFTER   # until this read succeeds
      @tried_at = now
      url = "#{link['webhook'].split('?').first.sub(%r{/+\z}, '')}/messages/#{id}"
      @thread = Thread.new do
        body = DraftHTTP.get(url).to_s
        text = content(body)
        bits = parse(text)
        if bits && @roster_id == id
          @bits = bits
          @read_at = Time.now.to_i
          save_cache(id, text, link)
          DraftUpdate.read(id, body, link)   # the draft's required connector, beside the roster (core/update.rb)
          DraftInstall.read(body, link['code']) if defined?(DraftInstall)   # the newest, for the title menu
          @next_read = now + READ_EVERY
        end
      end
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
    # which every engine has), how long it has gone unconfirmed by Discord (since the last read, or since launch
    # while there's none), the roster message it comes from and the bitset itself, so the bot can say how a roster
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

    # Whether the roster lets this species battle. True when there's no roster or it's empty: nothing is blocked.
    def drafted?(dexnum)
      return true unless blocking?
      return false unless dexnum.is_a?(Integer) && dexnum >= 0
      byte = @bits.getbyte(dexnum >> 3)
      !byte.nil? && byte[dexnum & 7] == 1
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

    # Whether the player's own Pokemon of this species may battle: drafted, and nothing waits on an update.
    def battles?(dexnum)
      !DraftUpdate.locked? && drafted?(dexnum)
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

    # The roster message's content from Discord's answer (the message as JSON), or nil.
    def content(body)
      m = body.match(/"content"\s*:\s*"((?:[^"\\]|\\.)*)"/)
      m && m[1].gsub(/\\(.)/, '\1')
    end

    # The cache: an "<roster message id>" line, its content, then its signature, for the CACHE_KEEP rosters read last
    # (one per link file in use: several saves can each have their own). It's only a copy of what Discord holds, so a
    # damaged or edited file (a byte that isn't UTF-8) never stops the roster: what can't be read is read again from
    # Discord. The signature (`sign`) is made with the link's secret, so a roster edited by hand, or a cache from
    # before signing, is ignored the same way and reads again from Discord.
    def cached
      return {} unless File.exist?(CACHE_FILE)
      File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split("\n").each_slice(3)
          .select { |id, text, sig| id.to_s.match?(/\A\d+\z/) && text && sig }.to_h { |id, text, sig| [id, [text, sig]] }
    rescue StandardError
      {}
    end

    def load_cache(id, link)
      text, sig = cached[id]
      sig && sig == sign(link, id, text.to_s.strip) ? parse(text.to_s.strip) : nil
    end

    def save_cache(id, text, link)
      rosters = cached.reject { |k, _| k == id }.to_a.last(CACHE_KEEP - 1) << [id, [text, sign(link, id, text)]]
      File.write("#{CACHE_FILE}.tmp", rosters.map { |k, (t, sig)| "#{k}\n#{t}\n#{sig}\n" }.join)
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the roster still holds for this session
    end

    # A keyed 64-bit FNV-1a of the roster message's id and content, keyed with the link's webhook (its secret). Pure
    # Ruby, so every engine signs the same. It stops a hand edit of the cache, not a player who reads this mod.
    def sign(link, id, text)
      hash = 0xcbf29ce484222325
      "#{link && link['webhook']}\n#{id}\n#{text}".each_byte { |b| hash = ((hash ^ b) * 0x100000001b3) & 0xffffffffffffffff }
      format('%016x', hash)
    end
  end
end

DraftHook.around('Scene_Map', :update, :roster) do |game|
  game.call
  DraftRoster.tick
end
