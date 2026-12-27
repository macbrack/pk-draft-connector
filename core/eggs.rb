# Draft eggs: the eggs a draft drafts one family each (poke-drafter's egg_pick rule `each`: Reborn's Onyx, Mystery and
# Forest Eggs), told beside the roster (core/roster.rb) in a line signed with the link's code as the bot's address is
# (DraftTracker.signed_line?), since a game that took an edited line would hatch any egg its player liked:
#
#   draft-eggs v1 <hatch|mark> <species>:<form>,... <signature>
#
# Each pair is what one of the trainer's egg picks hatches, in draft order. Where the game lets its player choose what
# an egg hatches, the choices they drafted get the gold check and the list starts on their egg pick; with `hatch` (the
# draft's /fairplay drafted_eggs:), where the game would pick at random it gives their egg pick instead. Each game's
# eggs.rb says what its eggs offer and where it chooses. No line (an older bot, a draft without such eggs, no egg pick
# yet): the drafted choices are still marked, by the roster.
#
# Read with every roster and kept for its link only. The line is kept on disk too, as the bot signed it, beside the
# roster it came with (`draft_eggs.txt`, under the roster's key), since an egg is given once: one met before the first
# read of a launch, or while the bot is out of reach, still gets the egg pick. The contract: poke-drafter
# docs/game-sync-spec.md, section 7 ("Eggs drafted their own way").
module DraftEggs
  LINE = /(?:^|"description"\s*:\s*")draft-eggs v1 (hatch|mark) ((?:\d{1,5}:\d{1,4},){0,31}\d{1,5}:\d{1,4}) ([0-9a-f]{64})(?:"|\r?$)/
  MARK_GAP = 4               # pixels between a choice's name and its check
  CACHE_FILE = 'draft_eggs.txt'
  CACHE_KEEP = 8             # lines kept on disk (one per link in use, as the roster's)

  @picks = []                # [[species, form]...] the newest roster's egg picks, for `@key`'s link
  @hatch = false             # whether the draft gives them where the game would pick at random
  @key = nil                 # the roster (DraftRoster.key) they came with
  @picker = nil              # the egg list on screen now: {names:, shown:, marks:, start:}, nil while there's none

  class << self
    attr_reader :picker

    # A roster the bot sent for `link` (background thread, DraftRoster.take): its egg line, if its signature checks
    # out, kept on disk with its roster's key.
    def read(link, body)
      found = body.to_s.scan(LINE).find { |mode, pairs, sig| signed?(link, mode, pairs, sig) }
      line = found && "draft-eggs v1 #{found.join(' ')}"
      take(link, line)
      save_cache(DraftRoster.key(link), line)
    rescue StandardError
      nil
    end

    # The link changed (core/roster.rb): the line last read for its roster, or none.
    def load(link)
      id = DraftRoster.key(link)
      take(link, id && cached[id])
    rescue StandardError
      nil
    end

    def take(link, line)
      found = line.to_s.match(LINE)
      found = nil unless found && signed?(link, found[1], found[2], found[3])
      @picks = found ? found[2].split(',').map { |pair| pair.split(':').map(&:to_i) } : []
      @hatch = !found.nil? && found[1] == 'hatch'
      @key = DraftRoster.key(link)
    end

    def signed?(link, mode, pairs, sig)
      DraftTracker.signed_line?(link, "draft-eggs v1 #{mode} #{pairs}", sig)
    end

    # {roster key => line} from the cache: the lines are the bot's own, so each is checked again as it's taken.
    def cached
      return {} unless File.exist?(CACHE_FILE)
      File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split("\n").map { |l| l.split(' ', 2) }
          .select { |id, line| id.to_s.match?(/\A\w+\z/) && line }.to_h
    rescue StandardError
      {}   # unreadable: read again from the bot
    end

    def save_cache(id, line)
      return if id.nil?
      kept = cached
      return if kept[id] == line
      kept.delete(id)
      lines = kept.to_a.last(CACHE_KEEP - 1)
      lines << [id, line] if line
      File.write("#{CACHE_FILE}.tmp", lines.map { |k, l| "#{k} #{l}\n" }.join)
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the line still holds for this session
    end

    # The egg picks of the link in use, while the draft is in force; none otherwise.
    def picks
      return [] unless @key && @key == DraftRoster.roster_id && DraftRoster.in_force?
      @picks
    end

    # Whether the game gives the egg picks where it would pick at random.
    def hatch?
      @hatch && !picks.empty?
    end

    # Of an egg's choices ([[species, form]...]), the one the player drafted from it: the first of their egg picks it
    # offers. nil when it offers none of them.
    def pick_in(choices)
      picks.each do |pair|
        i = choices.index(pair)
        return i if i
      end
      nil
    end

    # Which of an egg's choices get the gold check: those the roster lets battle, where the player's Draft Checks
    # choice shows checks (Checks or Both; Red X and Hide show none here, where every other choice would be crossed).
    def marked(choices)
      return [] if !DraftRoster.in_force? || DraftMarks.mark(true) != DraftMarks::BADGE
      choices.each_index.select { |i| choices[i][0] && DraftRoster.drafted?(*choices[i]) }
    end

    # While the game shows the list of an egg's choices (`names`, as it shows them; `choices`, [[species, form]...] in
    # the same order): the list it's shown in is marked and starts on the egg pick (`shown`, `start`). Never raises.
    def choosing(names, choices)
      @picker = begin
        marks = marked(choices)
        { names: names, marks: marks, start: pick_in(choices), shown: padded(names, marks) } if names.length == choices.length
      rescue StandardError
        nil
      end
      yield
    ensure
      @picker = nil
    end

    # The names as the list shows them: a marked one with room after it for its check, so the window, which fits its
    # widest name, leaves the check clear of the text.
    def padded(names, marks)
      gap = ' ' * space_for(14 + MARK_GAP)
      names.each_with_index.map { |name, i| marks.include?(i) ? "#{name}#{gap}" : name }
    end

    # How many spaces of the game's system font make `width` pixels (4 where it can't measure).
    def space_for(width)
      return 4 unless defined?(Bitmap) && respond_to?(:pbSetSystemFont, true)
      bitmap = Bitmap.new(16, 16)
      pbSetSystemFont(bitmap)
      space = bitmap.text_size(' ').width
      bitmap.dispose
      space.positive? ? (width + space - 1) / space : 4
    end

    # The list's window drew its row `index` (`rect`, in its contents): the check at the row's right end, if marked.
    def draw_mark(window, index, rect)
      picker = @picker
      return if picker.nil? || !picker[:marks].include?(index) || !window.respond_to?(:commands) ||
                !window.commands.equal?(picker[:shown])
      y = rect.y + (rect.height - 14) / 2
      pbDrawImagePositions(window.contents, [[DraftMarks::BADGE, rect.x + rect.width - 14 - MARK_GAP, y, 0, 0, -1, -1]])
    end
  end
end
