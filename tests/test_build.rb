# The build (tools/build.rb): one script per game from its sources in order, plus its assets, and every source file in
# the repo belongs to some game's build (a file no build lists would never reach a player).
require_relative 'support/rejuvenation'

root = File.expand_path('..', __dir__)
script = File.read(REJUV_SCRIPT, encoding: 'utf-8')
spec = GAMES['rejuvenation']
check("Rejuvenation's script is built where the game loads mods, after every other mod",
      spec[:script] == 'patch/Mods/zzzz_draft_connector.rb' && File.file?(REJUV_SCRIPT))
check("it holds each source once, in the listed order",
      spec[:sources].map { |s| script.index("# ---- #{s} ----\n") }.then { |at| at.all? && at == at.sort })
check("its header names the version and says where to edit", script.start_with?("# Pokemon Draft Connector test ") &&
      script.include?('edit the sources there, never this file'))
check("the build loaded into the game's script loader without an error", defined?(DraftHook) &&
      defined?(DraftTracker) && defined?(DraftRoster) && defined?(DraftMarks) && defined?(DraftWatch))
listed = GAMES.values.flat_map { |g| g[:sources] }
sources = Dir.chdir(root) { Dir['{core,games}/**/*.rb'] }
check("every source file is in some game's build", (sources - listed).empty?, (sources - listed).inspect)
check("and every listed one exists", listed.all? { |s| File.file?(File.join(root, s)) })
check("version.json holds the released version as x.y.z (scripts/release.py writes it)",
      release_version.match?(/\A\d+\.\d+\.\d+\z/))
notes = notes_for('1.0.0')
check("release notes are the version's CHANGELOG section", notes.start_with?('Unzip `draft-connector-rejuvenation.zip`') &&
      !notes.include?('1.1.0'))
check("then say how to install every game's zip", GAMES.keys.all? { |g| notes.include?("`draft-connector-#{g}.zip`") } &&
      notes.include?('Debug Game.bat'))
