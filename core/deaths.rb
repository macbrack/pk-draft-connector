# The death tally on the trainer card: how often the player's whole party was knocked out (`wipes`) and how often
# they reset or quit in the middle of a trainer battle (`resets`), the way out of a battle that was going badly, and
# apart from those, in a wild encounter (`wild_resets`: soft resets are also how shinies are hunted). Kept per
# playthrough (the trainer ID) in `draft_deaths.txt` beside the game, not in the save: loading an older save, the
# usual aftermath of a reset, must not undo the count.
#
# A battle writes a marker file as it starts and removes it as it ends. A marker still there when the game next looks
# (a reset runs every script again; quitting and starting again does too) with no battle under way means that battle
# never ended: one reset. The marker is never removed in an `ensure`, since a reset unwinds through the battle as an
# exception. Link battles and battles played as another character count nothing.
#
# Never raises into the game (AGENTS.md rule 1): a folder that can't be written keeps the tally for the session.
module DraftDeaths
  FILE = 'draft_deaths.txt'      # one "<trainer ID> <wipes> <resets> <wild resets>" line per playthrough (older: no last)
  MARKER = 'draft_battle.txt'    # "<trainer ID> <kind>" of the battle under way: kind `t` trainer, `w` wild
  @open = false                  # a battle of this launch is under way (reset by an F12 reset, as the battle is)
  @kept ||= {}                   # trainer ID => [wipes, resets, wild resets], kept over an F12 reset for a folder that can't be written

  class << self
    # [wipes, resets, wild resets] of the loaded playthrough, nil while there's none.
    def counts(id = DraftGame.player_id)
      return nil if id.nil?
      @kept[id] ||= read[id] || [0, 0, 0]
    rescue StandardError
      nil
    end

    # Called as a battle starts; true when it's being tracked (the player's own, not against another player's game).
    def begin_battle(online, trainer)
      settle
      return false if online || DraftGame.other_character?
      id = DraftGame.player_id
      return false if id.nil?
      File.write(MARKER, "#{id} #{trainer ? 't' : 'w'}")
      @open = true
    rescue StandardError
      false
    end

    # Called as that battle ends with the engine's decision (2: the player's party was knocked out).
    def end_battle(decision)
      @open = false
      File.delete(MARKER) if File.exist?(MARKER)
      add(DraftGame.player_id, 0) if decision == 2
    rescue StandardError
      nil
    end

    # A marker nobody is playing out is a battle the game was reset or closed in; counted once.
    def settle
      return if @open || !File.exist?(MARKER)
      id, kind = File.read(MARKER).split
      File.delete(MARKER)
      add(id.to_i, kind == 'w' ? 2 : 1) if id.to_s.match?(/\A\d+\z/)
    rescue StandardError
      nil
    end

    private

    # One more of a kind (0 wipes, 1 resets, 2 wild resets) for a playthrough, written at once.
    def add(id, kind)
      tally = counts(id)
      return if tally.nil?
      tally[kind] += 1
      all = read.merge(id => tally)
      File.write("#{FILE}.tmp", all.map { |k, n| "#{k} #{n.join(' ')}\n" }.join)
      File.rename("#{FILE}.tmp", FILE)
    rescue SystemCallError
      nil   # a read-only folder: the tally holds for this launch
    end

    def read
      return {} unless File.exist?(FILE)
      File.read(FILE).lines.map(&:split).select { |l| l.length.between?(3, 4) && l.all? { |v| v.match?(/\A\d+\z/) } }
          .to_h { |id, w, r, wild| [id.to_i, [w.to_i, r.to_i, wild.to_i]] }
    rescue StandardError
      {}
    end
  end
end
