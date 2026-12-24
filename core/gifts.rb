# Draft gifts: what a league's tournaments tell the game beside the roster (core/roster.rb), each line signed with the
# link's code as the bot's address is (DraftTracker.signed_line?), so nobody holding the webhook can write one:
#
#   draft-gift v1 <id> <ITEM> <signature>    a tournament prize to put in the save, once
#   draft-hold v1 <badges> <signature>       a tournament starts at that many badges and isn't over
#
# A prize goes in the bag on a quiet overworld (DraftUpdate.quiet?), with a word to the player, and its id is kept in
# the save ($PokemonGlobal's @draft_gifts) so it's never given twice. The bot hears of it (the `gift` event, core/
# watch.rb) only once a save holding it is written (`saved`): load an earlier save and the bot still offers it, so the
# player gets it again; save, and the bot stops offering it. A game without that item says so at once (`missing`), and
# the trainer picks another. No room in the bag: tried again later, the player told once a launch.
#
# Past the hold's badge count the player is told, once a launch, to wait for the tournament before the next gym. Only
# told: a gym battle the story leads into is never stopped, since a save stuck before it couldn't go on.
#
# Only the playthrough that claimed the link (DraftTracker.link) gets anything. The contract: poke-drafter
# docs/game-sync-spec.md, section 7 ("Tournaments") and section 8 (`gift`).
module DraftGifts
  GIFT = /(?:^|"description"\s*:\s*")draft-gift v1 ([0-9a-z]{1,20}) ([A-Z0-9]{1,40}) ([0-9a-f]{64})(?:"|\r?$)/
  HOLD = /(?:^|"description"\s*:\s*")draft-hold v1 (\d{1,3}) ([0-9a-f]{64})(?:"|\r?$)/
  CHECK_EVERY = 120          # map frames between looks (about 3 s at 40 fps)

  @offers = []               # [[id, ITEM]] the newest roster offers, for `@key`'s link
  @hold = nil                # the badge count the newest roster holds at, nil for none
  @key = nil                 # the roster (DraftRoster.key) they came with
  @frames = 0
  @told_full = false         # the player was told this launch that the bag had no room
  @told_hold = nil           # the hold the player was told of this launch

  class << self
    attr_accessor :offers, :hold, :off

    # A roster the bot sent for `link` (background thread, DraftRoster.take): its prizes and hold, those whose
    # signature checks out.
    def read(link, body)
      body = body.to_s
      ok = ->(line, sig) { DraftTracker.signed_line?(link, line, sig) }
      offers = body.scan(GIFT).select { |id, item, sig| ok.("draft-gift v1 #{id} #{item}", sig) }.map { |id, item, _| [id, item] }
      hold = body.scan(HOLD).find { |n, sig| ok.("draft-hold v1 #{n}", sig) }
      @offers, @hold, @key = offers, hold && hold[0].to_i, DraftRoster.key(link)
    rescue StandardError
      nil
    end

    # The save's record of prizes: {id => {'item' => the game's name for it, 'state' => given | told | missing}}.
    def record
      global = $PokemonGlobal
      return nil if global.nil?
      rec = global.instance_variable_get(:@draft_gifts)
      return rec if rec.is_a?(Hash)
      global.instance_variable_set(:@draft_gifts, {})
    end

    # Called once per map frame: gives what's offered and tells of the hold, at a quiet moment.
    def tick
      return if @off
      @frames += 1
      return if @frames < CHECK_EVERY
      @frames = 0
      return if @key.nil? || @key != DraftRoster.roster_id || DraftTracker.link.nil? || !DraftGame.ready?
      return unless DraftUpdate.quiet?
      give_offers
      tell_hold
    rescue StandardError => e
      @off = true   # a fault must never stop the game: switch off for this session, so it never raises twice
      echoln("Draft gifts switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
    end

    def give_offers
      rec = record
      return if rec.nil?
      @offers.each do |id, key|
        next if rec.key?(id)
        item = DraftGame.item_for(key)
        if item.nil?
          rec[id] = { 'item' => key, 'state' => 'missing' }
          DraftWatch.note('gift', { 'id' => id, 'item' => key, 'missing' => true })
          next
        end
        name = DraftGame.item_name(item)
        unless DraftGame.give_item(item)
          DraftUpdate.say(_INTL("Your tournament prize, {1}, is waiting: make room in your Bag for it.", name)) unless @told_full
          @told_full = true
          next
        end
        rec[id] = { 'item' => name, 'state' => 'given' }
        DraftUpdate.say(_INTL("You received {1}, your tournament prize! Save your game to keep it.", name))
      end
    end

    def tell_hold
      hold = @hold
      return if hold.nil? || @told_hold == hold || DraftGame.badges.length < hold
      @told_hold = hold
      DraftUpdate.say(_INTL("Your league's tournament starts at {1} badges. Wait for it to finish before you take on " \
                            "the next Gym.", hold))
    end

    # The player just saved (DraftTracker.saved): each prize the save now holds is told to the bot. A save loaded
    # from before tells it again at its next save, which the bot takes as said already.
    def saved
      rec = record
      return if rec.nil? || DraftTracker.link.nil?
      rec.each do |id, g|
        next unless g['state'] == 'given'
        DraftWatch.note('gift', { 'id' => id, 'item' => g['item'] })
        g['state'] = 'told'
      end
    rescue StandardError
      nil
    end
  end
end

DraftHook.around('Scene_Map', :update, :gifts) do |game|
  game.call
  DraftGifts.tick
end
