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
# Read with every roster, like the tournament lines (core/gifts.rb), and kept for its link only. The contract:
# poke-drafter docs/game-sync-spec.md, section 7 ("Eggs drafted their own way").
module DraftEggs
  LINE = /(?:^|"description"\s*:\s*")draft-eggs v1 (hatch|mark) ((?:\d{1,5}:\d{1,4},){0,31}\d{1,5}:\d{1,4}) ([0-9a-f]{64})(?:"|\r?$)/
  MARK_GAP = 4               # pixels between a choice's name and its check

  @picks = []                # [[species, form]...] the newest roster's egg picks, for `@key`'s link
  @hatch = false             # whether the draft gives them where the game would pick at random
  @key = nil                 # the roster (DraftRoster.key) they came with
  @picker = nil              # the egg list on screen now: {names:, shown:, marks:, start:}, nil while there's none

  class << self
    attr_reader :picker

    # A roster the bot sent for `link` (background thread, DraftRoster.take): its egg line, if its signature checks
    # out.
    def read(link, body)
      line = body.to_s.scan(LINE).find { |mode, pairs, sig| DraftTracker.signed_line?(link, "draft-eggs v1 #{mode} #{pairs}", sig) }
      @picks = line ? line[1].split(',').map { |pair| pair.split(':').map(&:to_i) } : []
      @hatch = !line.nil? && line[0] == 'hatch'
      @key = DraftRoster.key(link)
    rescue StandardError
      nil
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

    # Which of an egg's choices get the gold check: those the roster lets battle, unless the player hides marks.
    def marked(choices)
      return [] if !DraftRoster.in_force? || DraftMarks.style == :hidden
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
      return if picker.nil? || !picker[:marks].include?(index) || !window.commands.equal?(picker[:shown])
      y = rect.y + (rect.height - 14) / 2
      pbDrawImagePositions(window.contents, [[DraftMarks::BADGE, rect.x + rect.width - 14 - MARK_GAP, y, 0, 0, -1, -1]])
    end
  end
end
