# Builds each game's install folder from the shared core and that game's own files. The game script is ONE file, so an
# update replaces it whole and a renamed or removed source file can never linger in a player's game.
#
#   ruby tools/build.rb                     # dist/<game>/ for every game
#   ruby tools/build.rb 1.0.0 --zip         # the same, stamped with the version, plus dist/<game>.zip and dist/notes.md
#
# Options: --out DIR (default dist). The zips hold exactly what a player unzips into the game's folder.
require 'fileutils'

ROOT = File.expand_path('..', __dir__)

# Per game: the sources in load order (the game's facts first, then the shared core, then its hooks), where the built
# script goes and which asset folders go where, all relative to the game's folder.
GAMES = {
  'rejuvenation' => {
    title: 'Pokemon Rejuvenation',
    sources: %w[games/rejuvenation/game.rb core/http.rb core/tracker.rb core/roster.rb
                games/rejuvenation/battle.rb games/rejuvenation/marks.rb],
    # Rejuvenation loads patch/Mods/*.rb in name order; zzzz_ sorts after every other mod (the Aura pack's zzz_ and
    # zzz_zzz_ files included), so no mod loaded later can alias over its hooks.
    script: 'patch/Mods/zzzz_draft_connector.rb',
    assets: { 'assets/Graphics' => 'patch/Graphics', 'games/rejuvenation/Graphics' => 'patch/Graphics' }
  },
  'tectonic' => {
    title: 'Pokemon Tectonic',
    sources: %w[games/tectonic/game.rb core/http.rb core/tracker.rb core/roster.rb
                games/tectonic/battle.rb games/tectonic/marks.rb],
    # Tectonic's mod system: a folder in Plugins/ with a meta.txt, compiled into Data/PluginScripts.rxdata when the
    # game starts in Debug mode. Requiring Chasm Modding Base loads it after every plugin of the game itself.
    script: 'Plugins/Draft Connector/Draft Connector.rb',
    meta: 'Plugins/Draft Connector/meta.txt',
    assets: { 'assets/Graphics' => 'Graphics' }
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
    "# tools/build.rb; edit the sources there, never this file.\n\n#{parts.join("\n")}"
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

def notes_for(version)
  lines = File.readlines(File.join(ROOT, 'CHANGELOG.md'), chomp: true)
  start = lines.index { |l| l.match?(/\A##\s+v?#{Regexp.escape(version)}(\s|\z)/) }
  abort_with("CHANGELOG.md has no '## #{version}' section; add one before releasing") unless start
  text = lines[(start + 1)..].take_while { |l| !l.start_with?('## ') }.join("\n").strip
  abort_with("the '## #{version}' section in CHANGELOG.md is empty") if text.empty?
  text + "\n"
end

if $PROGRAM_NAME == __FILE__
  args = ARGV.dup
  out = File.expand_path((i = args.index('--out')) ? args.slice!(i, 2)[1] : File.join(ROOT, 'dist'))
  zip = !args.delete('--zip').nil?
  version = args.shift.to_s.sub(/\Av/, '')
  abort_with('zips need a version, for example: ruby tools/build.rb 1.0.0 --zip') if zip && version.empty?
  if !version.empty? && !version.match?(/\A\d+\.\d+\.\d+([-.][0-9A-Za-z.]+)?\z/)
    abort_with("not a version: #{version}")
  end
  FileUtils.mkdir_p(out)
  File.write(File.join(out, 'notes.md'), notes_for(version)) if zip
  GAMES.each do |game, spec|
    dir = build(game, spec, out, version.empty? ? 'dev' : version)
    next puts("build: #{dir}") unless zip
    archive = File.join(out, "draft-connector-#{game}.zip")
    FileUtils.rm_f(archive)
    Dir.chdir(dir) { system('zip', '-qrX', archive, '.') || abort_with("zip failed for #{game}") }
    puts "build: #{archive}"
  end
end
