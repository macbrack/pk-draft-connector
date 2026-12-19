# Builds each game's install folder from the shared core and that game's own files. The game script is ONE file, so an
# update replaces it whole and a renamed or removed source file can never linger in a player's game.
#
#   ruby tools/build.rb                     # dist/<game>/ for every game
#   ruby tools/build.rb --zip               # the same, stamped with version.json's version, plus dist/<game>.zip and
#                                           # dist/notes.md (that version's CHANGELOG section and how to install)
#
# Options: --out DIR (default dist). The zips hold exactly what a player unzips into the game's folder. The release
# workflow writes version.json and the CHANGELOG section (scripts/release.py), then runs the --zip build.
require 'fileutils'
require 'json'

ROOT = File.expand_path('..', __dir__)

# Per game: the sources in load order (the game's facts first, then the shared core, then its hooks), where the built
# script goes and which asset folders go where, all relative to the game's folder.
GAMES = {
  'rejuvenation' => {
    title: 'Pokemon Rejuvenation',
    sources: %w[core/hook.rb games/rebornverse/game.rb games/rejuvenation/game.rb core/http.rb core/tracker.rb core/roster.rb core/update.rb
                core/watch.rb games/rejuvenation/battle.rb core/marks.rb games/rebornverse/marks.rb
                games/rejuvenation/marks.rb games/rebornverse/watch.rb games/rejuvenation/watch.rb],
    # Rejuvenation loads patch/Mods/*.rb in name order; zzzz_ sorts after every other mod (the Aura pack's zzz_ and
    # zzz_zzz_ files included), so its hooks wrap theirs.
    script: 'patch/Mods/zzzz_draft_connector.rb',
    assets: { 'assets/Graphics' => 'patch/Graphics', 'assets/banner/Graphics' => 'patch/Graphics' },
    install: 'unzip it into the game folder (next to `Game.exe`).'
  },
  'reborn' => {
    title: 'Pokemon Reborn',
    sources: %w[core/hook.rb games/rebornverse/game.rb games/reborn/game.rb core/http.rb core/tracker.rb core/roster.rb core/update.rb
                core/watch.rb games/reborn/battle.rb core/marks.rb games/rebornverse/marks.rb games/reborn/marks.rb
                games/rebornverse/watch.rb games/reborn/watch.rb],
    # Reborn loads patch/Mods/*.rb in name order once its own scripts are in (ClientData.rb, startup); zzzz_ sorts
    # after the AllGen mod's own files. A customised AllGen can add files that sort later (zzzzz_...): a later alias
    # wraps the connector's hook (core/hook.rb), as long as nothing later replaces the same methods outright.
    script: 'patch/Mods/zzzz_draft_connector.rb',
    assets: { 'assets/Graphics' => 'patch/Graphics', 'assets/banner/Graphics' => 'patch/Graphics' },
    install: 'unzip it into the game folder (next to `Game.exe`).'
  },
  'tectonic' => {
    title: 'Pokemon Tectonic',
    sources: %w[core/hook.rb games/tectonic/game.rb core/http.rb core/tracker.rb core/roster.rb core/update.rb core/watch.rb
                games/tectonic/battle.rb core/marks.rb games/tectonic/marks.rb games/tectonic/watch.rb],
    # Tectonic's mod system: a folder in Plugins/ with a meta.txt, compiled into Data/PluginScripts.rxdata when the
    # game starts in Debug mode. Requiring Chasm Modding Base loads it after every plugin of the game itself.
    script: 'Plugins/Draft Connector/Draft Connector.rb',
    meta: 'Plugins/Draft Connector/meta.txt',
    assets: { 'assets/Graphics' => 'Graphics' },
    install: 'unzip it into the game folder (next to `Game.exe`), then start the game once with `Debug Game.bat`.'
  }
}.freeze

def abort_with(msg)
  warn "build: #{msg}"
  exit 1
end

# The built script: a header, then each source under a marker naming it, so an error's line can be traced back.
def script_for(game, spec, version)
  parts = spec[:sources].map do |src|
    path = File.join(ROOT, src)
    abort_with("#{game}: #{src} is missing") unless File.file?(path)
    "# ---- #{src} ----\n#{File.read(path, encoding: 'utf-8')}"
  end
  "# Pokemon Draft Connector #{version} for #{spec[:title]}: syncs the party, boxes and trainer card with the\n" \
    "# draft bot and keeps undrafted Pokemon out of battle. Built from macbrack/pokemon-draft-connector by\n" \
    "# tools/build.rb; edit the sources there, never this file.\n\n" \
    "DRAFT_CONNECTOR_VERSION = #{version.dump} unless defined?(DRAFT_CONNECTOR_VERSION)\n\n#{parts.join("\n")}"
end

# Tectonic's plugin description (Essentials' PluginManager reads Name, Version, Requires, Credits).
def meta_for(version)
  "Name      = Draft Connector\nVersion   = #{version}\nRequires  = Chasm Modding Base\n" \
    "Credits   = macbrack/pokemon-draft-connector\n"
end

def build(game, spec, out, version)
  dir = File.join(out, game)
  FileUtils.rm_rf(dir)
  script = File.join(dir, spec[:script])
  FileUtils.mkdir_p(File.dirname(script))
  File.write(script, script_for(game, spec, version))
  File.write(File.join(dir, spec[:meta]), meta_for(version)) if spec[:meta]
  spec[:assets].each do |from, to|
    FileUtils.mkdir_p(File.join(dir, to))
    FileUtils.cp_r(File.join(ROOT, from, '.'), File.join(dir, to))
  end
  dir
end

def release_version
  JSON.parse(File.read(File.join(ROOT, 'version.json'), encoding: 'utf-8')).fetch('version')
rescue Errno::ENOENT, JSON::ParserError, KeyError => e
  abort_with("version.json: #{e.message}")
end

# The release notes: the version's CHANGELOG section, then how to install each game's zip.
def notes_for(version)
  lines = File.readlines(File.join(ROOT, 'CHANGELOG.md'), chomp: true, encoding: 'utf-8')
  start = lines.index { |l| l.match?(/\A##\s+v?#{Regexp.escape(version)}(\s|\z)/) }
  abort_with("CHANGELOG.md has no '## #{version}' section; the release writes it from changes/") unless start
  text = lines[(start + 1)..].take_while { |l| !l.start_with?('## ') }.join("\n").strip
  abort_with("the '## #{version}' section in CHANGELOG.md is empty") if text.empty?
  install = GAMES.map { |game, spec| "- #{spec[:title]}: download `draft-connector-#{game}.zip` and #{spec[:install]}" }
  "#{text}\n\n**Install or update**\n#{install.join("\n")}\n"
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  out = File.expand_path((i = args.index('--out')) ? args.slice!(i, 2)[1] : File.join(ROOT, 'dist'))
  zip = !args.delete('--zip').nil?
  abort_with("unknown arguments: #{args.join(' ')} (the version comes from version.json)") unless args.empty?
  version = zip ? release_version : 'dev'
  abort_with("version.json: not a version: #{version}") unless version.match?(/\A(\d+\.\d+\.\d+|dev)\z/)
  FileUtils.mkdir_p(out)
  File.write(File.join(out, 'notes.md'), notes_for(version)) if zip
  GAMES.each do |game, spec|
    dir = build(game, spec, out, version)
    next puts("build: #{dir}") unless zip
    archive = File.join(out, "draft-connector-#{game}.zip")
    FileUtils.rm_f(archive)
    Dir.chdir(dir) { system('zip', '-qrX', archive, '.') || abort_with("zip failed for #{game}") }
    puts "build: #{archive}"
  end
end
