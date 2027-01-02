# Fair play: what the game saw that a league's admins should know about, sent with each post to the draft bot
# (poke-drafter docs/game-sync-spec.md, section 8). The connector only reports; the bot judges what's allowed in that
# draft and tells its admins.
#
# What it reports:
# - Debug: whether the game runs in debug mode, every debug menu command chosen and what the menu changed about the
#   money, badges and items, and every Pokemon changed through the debug menu (and which of its details changed).
# - Pokemon that come from nowhere: each new Pokemon in the party, boxes or day care that play didn't make (caught,
#   gifted, hatched and bred ones aren't noted), with where it came from. Every
#   Pokemon the game makes is stamped as it's made (made in the debug menu, in a trade, or in play), so one with no
#   stamp was made outside the game (a save editor) or before the connector was installed; a second copy of a
#   Pokemon the player already has is a duplicate. Evolution's own copy (Shedinja) is stamped as made in play.
# - Settings: the game's difficulty and every code (password) that's on, each time, and the first battle after any
#   of them changed, with the settings it was fought under.
# - Free switches: each battle in which the player took the Shift style's free switch (Reborn) (the offer to change Pokemon
#   as the foe sends in its next one), with how many; a switch on the player's own turn isn't one.
# - Important wins: each gym (a trainer battle won, then a badge), Elite Four member, Champion and the game's other
#   big fights (DraftGame.big_fight), with the team that won and the settings it was won under.
# - Play without the connector: each save it writes records the play time and save count; a save loaded later that
#   has more of either was played (and saved) without the connector, and the difference is reported. A save whose
#   Pokemon or money differ from what was written was changed outside the game.
# - Field moves (Cut, Surf, Strength...) used without the HM (or the TM that stands for one) or the badge they need,
#   as debug mode lets a player do, whoever knows the move. Once a move a map a launch.
# - Trades: with in-game characters and, where the game has them, with other players; a trade with another player
#   carries both Pokemon in full (personal ID, original trainer, IVs, EVs) and where this save had them from.
# - The game's files: a digest of its scripts and each mod file, once per launch.
# - The roster in use: the bitset itself and the message it came from, and once Discord hasn't confirmed it for half
#   an hour, every Pokemon of the player's it lets battle, in detail, so a roster that differs from the draft's shows
#   what it let through.
# - The save as the connector first found it (its baseline): every Pokemon in detail, the items, money, badges and
#   play time, so a link made on a save already under way shows the admins what was there before it could see.
#
# What happened waits in the save (on $PokemonGlobal, so a save carries what it saw) until a post that carried it is
# accepted, so quitting before a post loses nothing that was kept. Nothing here may raise into the game (AGENTS.md
# rule 1): each hook guards itself, and a fault switches the watch off for the session (and the posts say so).
module DraftWatch
  KEEP = 200                 # events waiting at most; past that the oldest go (counted in 'dropped')
  PER_POST = 50              # events in one post
  ROSTER_MONS = 600          # Pokemon an unconfirmed roster's report lists at most
  SLACK = 5                  # seconds of play time a save and its load may differ by
  BADGE_AFTER = 600          # seconds of play a badge may come after the battle that won it
  FIGHT_RESULTS = { 1 => 'won', 2 => 'lost', 5 => 'draw' }.freeze   # the engine's battle decisions, as a fight's result
  NUMBERED_STATUSES = %w[SLEEP POISON BURN PARALYSIS FROZEN].freeze   # PBStatuses 1-5, where an engine numbers them

  @context = nil             # what the game is doing that makes Pokemon: ['debug'], ['trade', who], ['online', who]
  @session = nil
  @files = nil               # the game's files, once worked out: {'game' => digest, 'mods' => [[path, digest]]}
  @files_sent = false
  @acked = 0                 # events the last accepted post carried, trimmed on the next look
  @baseline_acked = false    # the last accepted post carried the save's baseline: dropped on the next look
  @urgent = false            # something an admin should hear of at once was noted since the last look
  @won = nil                 # the last trainer battle won that no badge has followed yet (`fought`)
  @switches = 0              # free switches taken in the battle under way (`free_switch`)

  class << self
    attr_accessor :off, :files
    attr_reader :context

    # A random id for this launch of the game, so the bot can tell one sitting from the next.
    def session
      @session ||= format('%08x', rand(0x1_0000_0000))
    end

    # The save's record (created on first use): known Pokemon, events waiting, the last save's stamp.
    def ledger
      global = $PokemonGlobal
      return nil if global.nil?
      led = global.instance_variable_get(:@draft_watch)
      return led if led.is_a?(Hash)
      nil
    end

    def ledger!
      led = ledger
      return led if led || $PokemonGlobal.nil?
      led = { 'known' => {}, 'events' => [], 'serial' => 0, 'dropped' => 0 }
      $PokemonGlobal.instance_variable_set(:@draft_watch, led)
      led
    end

    # Runs the block with the game making Pokemon for this reason; restores the one before.
    def within(*why)
      before = @context
      @context = why
      yield
    ensure
      @context = before
    end

    def debug?
      !@context.nil? && @context[0] == 'debug'
    end

    # Where a Pokemon being made now comes from, kept on it ('copy' when it's a copy of another, made in play).
    def origin(copy = false)
      return @context.dup if @context
      copy ? ['copy'] : ['game']
    end

    # Records something that happened, with the play time. Returns the event (nil when the watch is off).
    def note(kind, fields = {})
      return nil if @off
      led = ledger!
      return nil if led.nil?
      # every event has an id, so the bot can tell one sent again (the save it waited in loaded again) from a new one,
      # and the badges the player had then, so the bot can say how far into the game it happened
      event = { 'k' => kind, 't' => DraftGame.play_time.to_i, 'b' => DraftGame.badges.length,
                'i' => rand(2**32).to_s(16) }.merge(fields)
      @urgent = true if urgent_kind?(kind, fields)
      led['events'] << event
      led['serial'] += 1
      if led['events'].length > KEEP
        led['events'].shift
        led['dropped'] += 1
      end
      event
    rescue StandardError => e
      fault(e)
    end

    # Everything but play's own: a Pokemon got from one of the game's characters, and such a trade.
    def urgent_kind?(kind, fields)
      !(kind == 'new' && fields['o'] == 'trade') && !(kind == 'trade' && !fields['online']) &&
        kind != 'fight'   # every trainer battle: sent with the save, not a post of its own
    end

    # Whether something urgent was noted since this was last asked (DraftTracker posts it without waiting).
    def urgent?
      was = @urgent
      @urgent = false
      was
    end

    # Guards a hook: a fault switches the watch off for this session and never reaches the game.
    def guard
      return nil if @off
      yield
    rescue StandardError => e
      fault(e)
    end

    # The fault is sent with every post after it (`fault`), so the admins know the watch saw nothing more this session.
    def fault(e)
      @off = true
      @fault = "#{e.class}: #{e.message}"[0, 120]
      echoln("Draft fair play switched off: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      nil
    end

    # ---- the overworld look (DraftTracker.look, every few seconds while linked) ----

    # Checks the Pokemon the player holds and the settings, and trims what the last accepted post carried. `link` is
    # the save's link (DraftTracker.link); `mons` every Pokemon the player holds (party, boxes, day care), eggs
    # included. A save starts a fresh record when it's first linked to a trainer of a draft (what it saw before
    # belongs to no draft); a new /gamelink for the same trainer and draft carries on with the one it has.
    def look(link, mons)
      guard do
        led = ledger!
        whose = [link['trainer'].to_s, (link['draft'] || 'live').to_s]
        if led['link'] != whose
          led.replace('link' => whose, 'known' => {}, 'events' => [], 'serial' => led['serial'].to_i,
                      'dropped' => 0, 'saved' => led['saved'], 'digest' => led['digest'], 'last_save' => led['last_save'])
        end
        trim(led)
        scan(led, mons)
        settings_changed(led)
        badge_won
        files_later
      end
    end

    def trim(led)
      if @baseline_acked
        led.delete('baseline') if led.equal?(@acked_ledger)
        @baseline_acked = false
      end
      return if @acked <= 0
      led['events'].shift(@acked) if led.equal?(@acked_ledger)   # another save loaded since: nothing to trim
      led['dropped'] = 0
      @acked = 0
    end

    # New Pokemon and second copies. The first look at a save the connector hasn't seen takes what it holds as known.
    def scan(led, mons)
      counts = Hash.new(0)
      mons.each { |p| (id = DraftGame.mon_id(p)) && counts[id] += 1 }
      known = led['known']
      if led['start'].nil?
        led['start'] = DraftGame.play_time.to_i
        counts.each { |id, n| known[id] = n }
        led['baseline'] = baseline_or_nil   # kept in the save until a post carrying it is accepted
        note('start', 'mons' => counts.length)
        return
      end
      counts.each do |id, n|
        had = known[id].to_i
        next if n <= had
        known[id] = n
        holders = mons.select { |p| DraftGame.mon_id(p) == id }
        mon = holders.last
        if had.zero?
          from = mon.instance_variable_get(:@draft_from)
          from = ['none'] unless from.is_a?(Array) && !from.empty?
          # play's own (caught, gifted, hatched, bred) is known but never noted: nobody judges it, and Reborn Tools'
          # Incubator breeds 300 eggs at once, which pushed everything else waiting out of the KEEP newest
          next if from[0].to_s == 'game'
          note('new', mon_fields(mon).merge('o' => from[0].to_s, 'w' => from[1]).compact)
        elsif holders.none? { |p| p.instance_variable_get(:@draft_from) == ['copy'] }
          note('copy', mon_fields(mon))   # a copy evolution made (Shedinja) is the game's own
        end
      end
    end

    def mon_fields(mon)
      d, s, f, l = DraftGame.entry(mon)
      { 'd' => d.to_i, 's' => s.to_s, 'f' => f.to_i, 'l' => l.to_i }
    end

    # The roster in use (DraftRoster.report) and, once Discord hasn't confirmed it for DraftRoster::UNCONFIRMED (when
    # the bot flags one that differs from the draft's), every Pokemon of the player's it lets battle, in detail and
    # where it's kept, so the admins see what that roster let through. Eggs can't battle and are left out.
    def roster_report
      out = DraftRoster.report
      return out if out.nil? || out['since'] < DraftRoster::UNCONFIRMED
      mons = roster_mons
      mons ? out.merge('mons' => mons) : out
    end

    # Like the baseline, Pokemon that can't be read are left out rather than switching the watch off.
    def roster_mons
      DraftGame.places.flat_map do |place, held|
        held.reject { |p| DraftGame.egg?(p) || !DraftRoster.drafted?(*DraftGame.entry(p).values_at(0, 2)) }
            .map { |p| mon_fields(p).merge(DraftGame.mon_detail(p)).merge('at' => place.to_s).compact }
      end.first(ROSTER_MONS)
    rescue StandardError => e
      echoln("Draft fair play: no roster Pokemon: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      nil
    end

    # A baseline that can't be read (a game whose Pokemon lack something it reads) is left out rather than switching
    # the whole watch off: it's taken once per save, so the rescue never costs a frame.
    def baseline_or_nil
      baseline
    rescue StandardError => e
      echoln("Draft fair play: no baseline: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      nil
    end

    # The save as the connector first found it: the play time, money, badges, every Pokemon where it's kept (the
    # party, each box, the day care) in detail, and the items (the bag, the PC).
    def baseline
      mons = DraftGame.places.flat_map do |place, held|
        held.map { |p| mon_fields(p).merge(DraftGame.mon_detail(p)).merge('at' => place.to_s).compact }
      end
      { 't' => DraftGame.play_time.to_i, 'money' => DraftGame.money.to_i, 'badges' => DraftGame.badges.length,
        'mons' => mons, 'items' => DraftGame.items.to_h { |place, list| [place.to_s, list] } }
    end

    # The game's difficulty and codes now: {'difficulty' => name or nil, 'codes' => [[names of one code]]}. Every
    # name a code has is sent (in events too), since a league may allow it by any of them.
    def settings
      raw = DraftGame.fair_settings
      { 'difficulty' => raw['difficulty'], 'codes' => (raw['codes'] || []).map { |c| c.map(&:to_s) }.sort }
    end

    # A change of difficulty or codes is reported, and the next battle is reported with the settings it's fought under.
    def settings_changed(led)
      now = settings
      before = led['settings']
      return if before == now
      led['settings'] = now
      led['battle_due'] = true
      return if before.nil?   # the first look: the post carries them
      was = before['codes']
      is = now['codes']
      note('setting', { 'from' => before['difficulty'], 'to' => now['difficulty'],
                        'on' => is - was, 'off' => was - is }.reject { |_, v| v.nil? || v == [] })
    end

    # ---- important wins ----

    # Called as a trainer battle of the player's own starts: who it's against, the team going in (each Pokemon with
    # its held item and moves) and the settings it's fought under, kept until it's over.
    def fight(vs)
      guard do
        next nil if DraftGame.other_character?
        mons = DraftGame.party.reject { |p| DraftGame.egg?(p) }
        team = mons.map do |p|
          detail = DraftGame.mon_detail(p)
          mon_fields(p).merge('item' => detail['item'], 'moves' => detail['moves']).compact
        end
        # :mons, the Pokemon themselves, never sent: how they came out of it is read off them as it ends (`fought`)
        { 'vs' => vs, 'map' => DraftGame.map_name, 'team' => team, 'settings' => settings,
          'badges' => DraftGame.badges, 't' => DraftGame.play_time.to_i, mons: mons }
      end
    end

    # Called as that battle ends with the engine's decision (1: won). An Elite Four member, the Champion or another of
    # the game's big fights is reported at once; any other win waits for a badge (`badge_won`).
    def fought(fight, decision)
      guard do
        next if fight.nil?
        # every trainer battle, with the difficulty it was fought on: a league can void a split's prize for one fought
        # off its hard mode (Boo League 9: AllGen), so the bot reports those (it knows the draft's rules; this doesn't)
        note('fight', { 'vs' => fight['vs'], 'map' => fight['map'], 'difficulty' => fight['settings']['difficulty'],
                        'result' => FIGHT_RESULTS[decision] || 'other' }.compact)
        next if decision != 1
        fight['switches'] = @switches if @switches.positive?   # taken in it: its win says so (`switched` follows)
        fight['team'] = fight['team'].zip(fight[:mons] || []).map { |m, p| p ? m.merge(vitals(p)) : m }
        kind = big_fight(fight['vs'])
        @won = kind ? nil : fight
        note('win', win_fields(fight, kind)) if kind
      end
    end

    # A link battle against another player's game, wrapped by each game's watch.rb around the method that plays it
    # out: the team that goes in, in detail, and the other side's personal ids, as they go in (items used up in the
    # battle come back after), noted with the result as it ends (spec section 8, `link`). The bot tells a tournament
    # match from any other battle by those ids, and checks the team against the one locked in.
    def linked(battle)
      seen = guard { link_sides(battle) }
      result = yield
      guard do
        decision = battle.instance_variable_get(:@decision) || result
        note('link', seen.merge('result' => FIGHT_RESULTS[decision] || 'other'))
      end if seen
      result
    end

    def link_sides(battle)
      return nil if DraftGame.other_character?
      side = ->(v) { Array(battle.instance_variable_get(v)).flatten.compact.reject { |p| DraftGame.egg?(p) } }
      { 'vs' => DraftGame.opponent_of(battle),
        'team' => side.(:@party1).first(6).map { |p| mon_fields(p).merge(DraftGame.mon_detail(p)).compact },
        'foe' => side.(:@party2).first(6).map { |p| mon_fields(p).merge('pid' => DraftGame.identity(p)['pid']).compact } }
    end

    # Elite Four members and Champions by the title their trainer type gives them (the name the battle shows), then
    # the game's own list.
    def big_fight(vs)
      return 'champion' if vs =~ /\bChampion\b/
      return 'elite4' if vs =~ /\bElite Four\b/
      DraftGame.big_fight?(vs) ? 'boss' : nil
    end

    # A badge that came soon after a trainer battle was won (the game hands it over as the leader's event ends): that
    # was the gym. Seen on the overworld look.
    def badge_won
      won = @won
      return if won.nil?
      return @won = nil unless (DraftGame.play_time.to_i - won['t']).between?(0, BADGE_AFTER)
      got = DraftGame.badges - won['badges']
      return if got.empty?
      @won = nil
      note('win', win_fields(won, 'gym').merge('badge' => got.min))
    end

    # How a Pokemon came out of a battle, read as it ends (the battle writes its HP and status through to the party's
    # Pokemon, and nothing has healed them yet): its HP, its most and its status (none once fainted, as the engine
    # clears it), for the #progress post. An engine that numbers its statuses (PBStatuses 1-5) is named as one that
    # keys them (:POISON).
    def vitals(mon)
      hp = mon.respond_to?(:hp) ? mon.hp : nil
      return {} unless hp.is_a?(Integer)
      st = mon.respond_to?(:status) ? mon.status : nil
      st = st.positive? ? NUMBERED_STATUSES[st - 1] : nil if st.is_a?(Integer)
      st = nil if hp <= 0 || st == :NONE
      { 'hp' => hp, 'mhp' => mon.respond_to?(:totalhp) ? mon.totalhp.to_i : nil, 'st' => st&.to_s&.upcase }.compact
    end

    def win_fields(fight, kind)
      { 'vs' => fight['vs'], 'kind' => kind, 'map' => fight['map'], 'difficulty' => fight['settings']['difficulty'],
        'codes' => fight['settings']['codes'], 'team' => fight['team'], 'switches' => fight['switches'] }.compact
    end

    # Called as a battle starts: the first battle after the settings changed is reported, with them, and the player's
    # own undrafted Pokemon taken into it (battles block them, so taking one in is worth a look), each once a session.
    def battle(vs, online)
      @switches = 0
      guard do
        led = ledger
        next if led.nil? || online
        undrafted_in_battle(vs)
        next unless led['battle_due']
        led['battle_due'] = false
        now = led['settings'] || settings
        note('battle', { 'vs' => vs, 'map' => DraftGame.map_name, 'difficulty' => now['difficulty'],
                         'codes' => now['codes'] }.compact)
      end
    end

    def undrafted_in_battle(vs)
      return unless DraftRoster.in_force?
      @warned ||= {}
      team = DraftRoster.own(DraftGame.party).reject do |p|
        DraftGame.egg?(p) || DraftRoster.drafted?(*DraftGame.entry(p).values_at(0, 2)) || @warned[DraftGame.mon_id(p) || p.object_id]
      end
      return if team.empty?
      team.each { |p| @warned[DraftGame.mon_id(p) || p.object_id] = true }
      note('undrafted', 'vs' => vs, 'team' => team.map { |p| mon_fields(p) })
    end

    # Called as the player takes a free switch (each game's watch.rb knows the engine's offer of one).
    def free_switch
      guard { @switches += 1 }
    end

    # Called as a battle ends: the free switches it had, as one event (none in a battle against another player's
    # game, or while the player plays someone else).
    def switched(vs, online)
      guard do
        n = @switches
        @switches = 0
        next if n.zero? || online || DraftGame.other_character?
        note('free_switch', { 'vs' => vs, 'map' => DraftGame.map_name, 'n' => n,
                              'difficulty' => settings['difficulty'] }.compact)
      end
    end

    # ---- saving and loading ----

    # Called just before the game writes a save: what it writes, to check when it's loaded again.
    def saving
      guard do
        led = ledger!
        next if led.nil?
        led['saved'] = [DraftGame.play_time.to_i, DraftGame.save_count.to_i + 1, DraftGame.game_version.to_s]
        led['digest'] = digest
        # when the player last saved, for the league's admins (`/gamelinks`); it's written into the save itself, so a
        # save loaded later says when it was made
        led['last_save'] = [Time.now.to_i, DraftGame.play_time.to_i, DraftGame.save_count.to_i + 1]
      end
    end

    # Called once a save is loaded: play and saves since the connector wrote it, and whether it was changed outside
    # the game. A game update may convert what a save holds as it loads, so the Pokemon are only compared when the
    # save was written by the same version of the game.
    def loaded
      @won = nil   # a battle won in the save played before isn't this one's
      guard do
        led = ledger
        next if led.nil? || !led['saved'].is_a?(Array)
        time, count, version = led['saved']
        played = DraftGame.play_time.to_i - time.to_i
        saves = DraftGame.save_count.to_i - count.to_i
        # the same save loaded again reports the same thing: its id says it's the one the bot already has
        same = "s#{time.to_i.to_s(16)}-#{count.to_i.to_s(16)}"
        if saves > 0
          note('offline', 'secs' => [played, 0].max, 'saves' => saves, 'i' => same)
        elsif played.abs > SLACK || (version.to_s == DraftGame.game_version.to_s && led['digest'] && led['digest'] != digest)
          note('edited', 'i' => same)
        end
        led['saved'] = nil
      end
    end

    # What a save holds that only play should change: each Pokemon's identity and makeup, and the money.
    def digest
      parts = DraftGame.held.map { |p| DraftGame.mon_digest(p) }
      parts << DraftGame.money.to_i
      text = Marshal.dump(parts)
      crc(text).to_s(16)
    end

    # A checksum of some text: crc32 where the engine has Zlib, else Ruby's own sum.
    def crc(text)
      defined?(Zlib) ? Zlib.crc32(text) : text.sum(32)
    end

    # ---- the game's files ----

    # Works the files out once per launch, on a background thread (it reads every script).
    def files_later
      return if @files || @files_thread
      @files_thread = Thread.new do
        @files = DraftGame.game_files
      rescue StandardError, ScriptError   # a thread's exception would stop the game
        @files = { 'game' => nil, 'mods' => [] }
      end
    end

    def file_digest(path)
      data = File.binread(path)
      format('%08x-%x', crc(data), data.bytesize)
    end

    # ---- the post ----

    # What changes the post's fingerprint: something new happened, the settings changed (a mod pack's too), the player
    # saved, or a post took its PER_POST events and left more waiting (they follow in the next post, not at the next
    # change).
    def fingerprint
      led = ledger
      return nil unless led
      [led['serial'], led['settings'], DraftLimits.report, led['last_save'], !@files.nil?,
       [led['events'].length - PER_POST, 0].max, @off]
    end

    # The "watch" object of a post, how many events it carries, whether it carries the files, and the save's record
    # they came from (for `acked`).
    def payload
      led = ledger || {}
      events = (led['events'] || []).first(PER_POST)
      now = led['settings'] || settings
      out = { 'session' => session, 'debug' => DraftGame.debug?, 'setup' => DraftGame.setup_run?,
              'version' => DraftGame.connector_version, 'difficulty' => now['difficulty'], 'codes' => now['codes'],
              'packs' => DraftGame.code_packs, 'dropped' => led['dropped'].to_i, 'events' => events,
              'tools' => DraftLimits.report, 'mega' => DraftGame.mega_slots }
      at, play, count = led['last_save']
      out['saved'] = { 'at' => at.to_i, 'play' => play.to_i, 'count' => count.to_i } if at
      out['files'] = @files if @files && !@files_sent
      out['baseline'] = led['baseline'] if led['baseline']
      out['fault'] = @fault if @off && @fault
      out['roster'] = roster_report
      [out.compact, events.length, %w[files baseline].select { |k| out.key?(k) }, ledger]
    end

    # A post that carried `count` events of the save's record `led`, and the parts named in `sent` ('files',
    # 'baseline'), was accepted. Called from the post's thread; the events and baseline are dropped on the main
    # thread's next look, if that save is still loaded.
    def acked(count, sent, led)
      unless led.equal?(@acked_ledger)
        @acked = 0
        @baseline_acked = false
      end
      @acked_ledger = led
      @acked += count
      @files_sent = true if sent.include?('files')
      @baseline_acked = true if sent.include?('baseline')
    end

    # ---- what the game's hooks call ----

    # The debug menu: opening it, and everything made while it's open, is debug. What it changed about the money,
    # badges and items is its own event as it closes ('changes'), and the report goes out at once.
    def debug_menu
      opened = note('debug_menu', 'c' => 'open')
      before = holdings if opened
      within('debug') { yield }
    ensure
      after = holdings if before
      guard do
        changes = holdings_changed(before, after)
        note('debug_menu', changes.merge('c' => 'changes')) unless changes.empty?
      end if after
      DraftTracker.now if opened
    end

    # The money, badges and items (each item's count, the bag and the PC together), to see what the debug menu
    # changed. Read only as it opens and closes. Like the baseline, one that can't be read is left out rather than
    # switching the whole watch off.
    def holdings
      return nil if @off
      counts = Hash.new(0)
      DraftGame.items.each { |_place, list| list.each { |name, n| counts[name] += n.to_i } }
      { 'money' => DraftGame.money.to_i, 'badges' => DraftGame.badges.length, 'items' => counts }
    rescue StandardError => e
      echoln("Draft fair play: no holdings: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      nil
    end

    # What changed between two `holdings`: money and badges as [before, after], items as [name, more or fewer].
    def holdings_changed(before, after)
      out = {}
      %w[money badges].each { |k| out[k] = [before[k], after[k]] if before[k] != after[k] }
      items = (before['items'].keys | after['items'].keys).map { |n| [n, after['items'][n] - before['items'][n]] }
      items.reject! { |_, d| d.zero? }
      out['items'] = items.first(50) unless items.empty?
      out
    end

    # The debug screen for one Pokemon: what it changed (the Pokemon's instance variables, by name). It's urgent, but
    # waits for the player to leave the menus (the next overworld look), so a run of edits goes out as one report.
    def pokemon_debug(pkmn)
      before = guard { snapshot(pkmn) }
      within('debug') { yield }
    ensure
      guard do
        after = snapshot(pkmn)
        changed = before ? (before.keys | after.keys).reject { |k| before[k] == after[k] } : []
        note('debug_pokemon', mon_fields(pkmn).merge('c' => changed.map { |k| k.to_s.delete('@') }))
      end
    end

    # A field move the game just let the player use (`used`, what the game's own method returned), noted when the
    # player lacks the HM (or the TM that stands for one) or the badge it needs (DraftGame.field_missing), whoever
    # knows the move (MacLeod's rule), as debug mode allows. `active` is a move already in force (Strength), whose
    # method answers yes without using it again; `map` is where it was used. Once a move a map a launch, so a run
    # of trees is one report; it's urgent, since the player can't undo the way it opened.
    def field_move(move, used, active = false, map = DraftGame.map_name)
      return unless used && !active
      guard do
        lacks = DraftGame.field_missing(move)
        next if lacks.nil? || lacks.empty?
        key = [move, map]
        next if (@field_seen ||= {})[key]
        @field_seen[key] = true
        note('field_move', { 'move' => DraftGame.named(:getMoveName, move), 'map' => map, 'lacks' => lacks,
                             'debug' => DraftGame.debug? }.compact)
      end
    end

    # A trade of the party's Pokemon at `index`, with an in-game character or (online) another player's game.
    def trade(index, with, online)
      gave = $Trainer.party[index]
      result = within(online ? 'online' : 'trade', with.to_s) { yield }
      guard do
        got = $Trainer.party[index]
        unless got.equal?(gave)
          # one built before the trade (sent by the other game) wasn't made inside it: it still came from the trade
          got.instance_variable_set(:@draft_from, [online ? 'online' : 'trade', with.to_s]) \
            if got && !got.instance_variable_get(:@draft_from)
          traded(gave, got, with, online)
        end
      end
      result
    end

    # A trade with another player carries each Pokemon in full (its personal ID, original trainer, IVs and EVs) and
    # where this save had it from, so the bot can pair it with the other game's report and tell whether what came
    # really left that player's linked save; a trade with one of the game's characters needs only what it was.
    def traded(gave, got, with, online)
      fields = { 'with' => with.to_s, 'online' => online }
      fields['gave'] = online ? traded_mon(gave) : mon_fields(gave) if gave
      fields['got'] = online ? traded_mon(got) : mon_fields(got) if got
      note('trade', fields)
    end

    # One Pokemon of a trade with another player. One with no stamp that the save holds on record ('known') was there
    # when the connector first saw the save, made before it was installed ('held'); one made outside the game since was
    # reported as it appeared (a 'new' event with no record). Like the baseline, detail that can't be read is left out
    # rather than switching the watch off.
    def traded_mon(mon)
      from = mon.instance_variable_get(:@draft_from)
      out = mon_fields(mon).merge('o' => from.is_a?(Array) && !from.empty? ? from[0].to_s : held_before?(mon) ? 'held' : 'none')
      out.merge(DraftGame.mon_detail(mon)).compact
    rescue StandardError => e
      echoln("Draft fair play: a traded Pokemon unread: #{e.class}: #{e.message}") if respond_to?(:echoln, true)
      out
    end

    def held_before?(mon)
      id = DraftGame.mon_id(mon)
      led = ledger
      !id.nil? && !led.nil? && led['known'].key?(id)
    end

    # A Pokemon's instance variables, each as a copy, to see what the debug screen changed.
    def snapshot(pkmn)
      pkmn.instance_variables.reject { |v| v == :@draft_from }.to_h do |v|
        x = pkmn.instance_variable_get(v)
        [v, (Marshal.dump(x) rescue x.inspect)]   # rescue: a value Marshal can't write (never one the save holds)
      end
    end

    # JSON for the payload's values: Hash, Array, String, Symbol, Integer, true, false, nil.
    def json(v)
      case v
      when Hash then "{#{v.map { |k, x| "#{DraftHTTP.json_str(k)}:#{json(x)}" }.join(',')}}"
      when Array then "[#{v.map { |x| json(x) }.join(',')}]"
      when Integer then v.to_s
      when true, false then v.to_s
      when nil then 'null'
      else DraftHTTP.json_str(v)
      end
    end
  end

  # The hooks every game shares, on its own classes: its Pokemon, its debug menu's command list.
  def self.hook(pokemon:, commands:)
    # Every Pokemon the game makes is stamped with where it came from (DraftWatch.origin).
    DraftHook.around(pokemon, :initialize, :watch) do |game, *args, **kw, &blk|
      game.call(*args, **kw, &blk)
      DraftWatch.guard { @draft_from = DraftWatch.origin }
    end
    DraftHook.around(pokemon, :initialize_copy, :watch) do |game, other|
      game.call(other)
      DraftWatch.guard { @draft_from = DraftWatch.origin(true) }
    end

    # A debug menu command chosen.
    DraftHook.around(commands, :getCommand, :watch) do |game, index|
      cmd = game.call(index)
      DraftWatch.note('debug_menu', 'c' => cmd.to_s) if cmd && DraftWatch.debug?
      cmd
    end

    # The first battle after the settings changed, every trainer battle, to see what it won, and the free switches
    # each battle had (a battle against another player's game is left out of all three). Declared after the game's
    # own battle hook, so it's outermost: what it sees doesn't depend on the battle blocking anyone.
    DraftHook.around('PokeBattle_Battle', :pbStartBattle, :watch) do |game, *args|
      vs, online, fight = DraftWatch.guard do
        foe = DraftGame.opponent_of(self)
        live = DraftGame.online_battle?(self)
        DraftWatch.battle(foe, live)
        [foe, live, live || !DraftGame.trainer_battle?(self) ? nil : DraftWatch.fight(foe)]
      end
      deaths = DraftDeaths.begin_battle(online, DraftGame.trainer_battle?(self))   # a reset unwinds through here: the marker stays (core/deaths.rb)
      result = game.call(*args)
      DraftDeaths.end_battle(instance_variable_get(:@decision) || result) if deaths
      DraftWatch.fought(fight, instance_variable_get(:@decision) || result) if fight
      DraftWatch.switched(vs, online)
      result
    end
  end
end
