# Draft update: a draft that requires the newest connector (the bot's `/fairplay require_update:`) says so beside the
# roster this game already reads (core/roster.rb): a line after it from the bot's own address, an embed on the
# roster message through the webhook:
#
#   draft-update v1 <version> <block at>
#
# While this connector is older than <version>, the player is told on the overworld as soon as the game learns it,
# once each time the game starts, and after every battle; from <block at> (unix time, an hour after the release came
# out) the player's own Pokemon can't battle until they install it (each game's battle.rb asks `locked?` through
# DraftRoster.keeping? and battles?). Only battles: nothing outside them changes (MacLeod's rule). A link battle
# against another player's game is never blocked, as with the roster.
#
# The last requirement read for each roster message is kept in `draft_update.txt` next to the link files, so it
# holds offline and from the first battle after a restart. No embed (the draft doesn't require it, or the bot
# predates it) means nothing to do. The contract: poke-drafter docs/game-sync-spec.md, section 7.
module DraftUpdate
  PREFIX = 'draft-update v1 '
  CACHE_FILE = 'draft_update.txt'
  CHECK_EVERY = 120          # map frames between looks for a moment to tell the player (about 3 s at 40 fps)
  RED = '\\c[2]'             # the message box's red: Essentials' text colour 2, in Rejuvenation, Reborn and Tectonic
  CACHE_KEEP = 8             # requirements kept on disk (one per link in use, as the roster's)

  @need = nil                # [version, block at] of the roster message read last, nil while there's none
  @due = true                # the player hasn't been told since the game started, the requirement came or a battle
  @frames = 0

  class << self
    attr_accessor :need, :due, :off, :told_locked

    # The requirement in the bot's answer with the roster (its own lines, or a roster message's JSON), nil when it
    # carries none.
    def parse(body)
      m = body.to_s.match(/(?:^|"description"\s*:\s*")#{Regexp.escape(PREFIX)}(\d+\.\d+\.\d+) (\d+)(?:"|\r?$)/)
      m && [m[1], m[2].to_i]
    end

    # A roster message was read (background thread): its requirement, kept for that message. A new or changed
    # requirement is told at the next safe moment.
    def read(roster_id, body, link)
      need = parse(body)
      if need != @need
        @due = true
        @told_locked = false
      end
      @need = need
      save_cache(roster_id, need, link)
    end

    # The link changed (core/roster.rb): the requirement last read for its roster message, or none.
    def load(roster_id, link)
      @need = roster_id ? cached(link)[roster_id] : nil
      @due = true
      @told_locked = false
    end

    # Whether this connector is older than the one the draft requires (`need`, read once: the roster thread can
    # replace @need at any moment). A build without a release version (a test build) never is.
    def outdated?(need = @need)
      return false if need.nil?
      have = version(DraftGame.connector_version)
      !have.nil? && (have <=> version(need[0])) == -1
    end

    # Whether the hour to update is up: the player's own Pokemon can't battle.
    def locked?(now = Time.now.to_i, need = @need)
      outdated?(need) && now >= need[1]
    end

    def version(text)
      m = text.to_s.match(/\A(\d+)\.(\d+)\.(\d+)\z/)
      m && m.captures.map(&:to_i)
    end

    # What the player is told, in red (the message box's colour 2 in every game, so it stands out from the story's
    # text): before the hour is up, how long they have; after, that battles wait for it.
    def message(now = Time.now.to_i, need = @need)
      return '' if need.nil?
      text = if locked?(now, need)
               _INTL("Your Pokémon can't battle until you update the Pokémon Draft Connector to {1}.", need[0])
             else
               mins = [(need[1] - now + 59) / 60, 1].max
               _INTL("Pokémon Draft Connector {1} is out. Update within {2} minutes, or your Pokémon can't battle " \
                     "until you do.", need[0], mins)
             end
      RED + text + ' ' + where_to_get
    end

    # Where the update is: the title menu while it offers one (core/install.rb), else Discord.
    def where_to_get
      return _INTL("Get it with /connector in Discord.") unless defined?(DraftInstall) && DraftInstall.available
      _INTL("Save, restart the game and choose Update Draft Connector on the title screen (or get it with " \
            "/connector in Discord).")
    end

    # A battle ended (each game's battle.rb): tell the player again at the next safe moment.
    def battled
      @due = true
    end

    # Called once per map frame: tells the player when it's due (and once more as the hour runs out), the connector
    # is out of date and nothing else is on screen.
    def tick
      return if @off
      @frames += 1
      return if @frames < CHECK_EVERY
      @frames = 0
      need = @need
      return unless outdated?(need)
      now = Time.now.to_i
      locked = locked?(now, need)
      @due = true if locked && !@told_locked
      return unless @due && quiet?
      @due = false
      @told_locked = locked
      say(message(now, need))
    rescue StandardError => e
      @off = true   # a fault must never stop the game: switch off for this session, so it never raises twice
      echoln("Draft update switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    # The overworld with nothing going on: no event running, no message up, the player standing still.
    def quiet?
      return false if $game_temp.nil? || $game_player.nil? || DraftGame.other_character?
      return false if $game_temp.respond_to?(:message_window_showing) && $game_temp.message_window_showing
      return false if $game_player.respond_to?(:moving?) && $game_player.moving?
      interpreter = $game_system.respond_to?(:map_interpreter) ? $game_system.map_interpreter : nil
      !(interpreter.respond_to?(:running?) && interpreter.running?)
    end

    # Rejuvenation and Reborn define Kernel.pbMessage; Tectonic a private pbMessage every object has.
    def say(text)
      Kernel.respond_to?(:pbMessage) ? Kernel.pbMessage(text) : pbMessage(text)
    end

    # The cache: one "<roster key> <version> <block at> <signature>" line per roster read last (DraftRoster.key), signed with the
    # link's secret (DraftRoster.sign) so a requirement lifted by hand, or a file from before signing, is read again
    # from Discord.
    def cached(link)
      return {} unless File.exist?(CACHE_FILE)
      File.read(CACHE_FILE, encoding: 'utf-8').scrub('').split("\n").map(&:split)
          .select { |id, v, at, sig| id.to_s.match?(/\A\w+\z/) && version(v) && at.to_s.match?(/\A\d+\z/) &&
                                     sig == sign(link, id, v, at) }
          .map { |id, v, at, _| [id, [v, at.to_i]] }.to_h
    rescue StandardError
      {}   # unreadable: read again from Discord (a damaged byte is dropped above)
    end

    def save_cache(roster_id, need, link)
      kept = cached(link)
      return if kept[roster_id] == need
      kept.delete(roster_id)
      lines = kept.to_a.last(CACHE_KEEP - 1)
      lines << [roster_id, need] if need
      File.write("#{CACHE_FILE}.tmp", lines.map { |id, (v, at)| "#{id} #{v} #{at} #{sign(link, id, v, at)}\n" }.join)
      File.rename("#{CACHE_FILE}.tmp", CACHE_FILE)
    rescue StandardError
      nil   # a read-only folder: the requirement still holds for this session
    end

    def sign(link, id, v, at)
      DraftRoster.sign(link, "update:#{id}", "#{v} #{at}")
    end
  end
end

DraftHook.around('Scene_Map', :update, :update) do |game|
  game.call
  DraftUpdate.tick
end
