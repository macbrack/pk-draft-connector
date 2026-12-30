# Draft limits: a league's limits on the settings of a mod pack the game runs beside the connector (poke-drafter's
# /fairplay tools; the first is Reborn Tools, macbrack/pk-reborn-tools), told beside the roster (core/roster.rb) in a
# line per pack signed with the link's code (DraftTracker.signed_line?), since a game that took an edited line would
# let its player lift them:
#
#   draft-limits v1 <pack> <setting>=<off|most>,... <signature>
#
# `off` keeps the setting off; a number is the most an amount setting may be, or a named value's worth (Reborn Tools'
# Candy Sell Value: Off 2, Scaled 1, Zero 0). The pack reads them itself (`for`) and
# keeps its settings within them while the linked save is played; the connector only carries them, and reports what
# the pack's settings are in force (`report`, the post's `watch.tools`) so the bot sees a game that doesn't keep to
# them. No line for a pack (an older bot, a draft without limits): nothing is limited.
#
# Read with every roster and kept for its link only, and kept on disk too, as the bot signed it, beside the roster it
# came with (`draft_limits.txt`, under the roster's key), so the limits still hold in a launch that can't reach the
# bot. The contract: poke-drafter docs/game-sync-spec.md, section 7 ("Limits on a mod pack's settings").
module DraftLimits
  LINE = /(?:^|"description"\s*:\s*")draft-limits v1 ([a-z0-9-]{1,40}) ((?:[a-z0-9_]{1,40}=(?:off|\d{1,6}),){0,63}[a-z0-9_]{1,40}=(?:off|\d{1,6})) ([0-9a-f]{64})(?:"|\r?$)/
  CACHE_FILE = 'draft_limits.txt'
  CACHE_KEEP = 8             # rosters whose lines are kept on disk (one per link in use, as the roster's)

  @limits = {}               # pack => {setting => false or the most}, from the newest roster for `@key`'s link
  @key = nil                 # the roster (DraftRoster.key) they came with

  class << self
    # A roster the bot sent for `link` (background thread, DraftRoster.take): its limit lines whose signatures check
    # out, kept on disk with its roster's key.
    def read(link, body)
      lines = body.to_s.scan(LINE).select { |pack, list, sig| signed?(link, pack, list, sig) }
                  .map { |found| "draft-limits v1 #{found.join(' ')}" }
      take(link, lines)
      save_cache(DraftRoster.key(link), lines)
    rescue StandardError
      nil
    end

    # The link changed (core/roster.rb): the lines last read for its roster, or none.
    def load(link)
      id = DraftRoster.key(link)
      take(link, id ? cached.fetch(id, []) : [])
    rescue StandardError
      nil
    end

    def take(link, lines)
      found = {}
      lines.each do |line|
        m = line.to_s.match(LINE)
        next unless m && signed?(link, m[1], m[2], m[3])
        found[m[1]] = m[2].split(',').to_h do |pair|
          name, most = pair.split('=', 2)
          [name, most == 'off' ? false : most.to_i]
        end
      end
      @limits = found
      @key = DraftRoster.key(link)
    end

    def signed?(link, pack, list, sig)
      DraftTracker.signed_line?(link, "draft-limits v1 #{pack} #{list}", sig)
    end

    # The limits on `pack`'s settings while the save being played is the linked one: {setting => false or the most}.
    # Empty otherwise. The packs ask at each read of a setting, so this only compares and looks up.
    def for(pack)
      return {} unless @key && @key == DraftRoster.roster_id
      @limits[pack] || {}
    end

    # What the post's watch says of the packs (spec section 8, `tools`): for each pack the game runs, its settings in
    # force (DraftGame.pack_settings: {setting => true, false or the amount}), whether the pack keeps to limits, and
    # the limits the game holds for it now. Empty when it runs none.
    def report
      DraftGame.pack_settings.to_h do |pack, found|
        [pack, found.merge('limits' => self.for(pack).transform_values { |v| v == false ? 'off' : v })]
      end
    rescue StandardError
      {}
    end

    # {roster key => [line...]} from the cache: the lines are the bot's own, so each is checked again as it's taken.
    def cached
      return {} unless File.exist?(CACHE_FILE)
      File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split("\n").each_with_object({}) do |l, out|
        id, line = l.split(' ', 2)
        (out[id] ||= []) << line if id.to_s.match?(/\A\w+\z/) && line
      end
    rescue StandardError
      {}   # unreadable: read again from the bot
    end

    def save_cache(id, lines)
      return if id.nil?
      kept = cached
      return if kept.fetch(id, []) == lines
      kept.delete(id)
      kept = kept.to_a.last(CACHE_KEEP - 1)
      kept << [id, lines] unless lines.empty?
      File.write("#{CACHE_FILE}.tmp", kept.flat_map { |k, ls| ls.map { |l| "#{k} #{l}\n" } }.join)
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the limits still hold for this session
    end
  end
end
