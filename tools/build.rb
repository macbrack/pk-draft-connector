# Builds each game's install folder from the shared core and that game's own files. The game script is ONE file, so an
# update replaces it whole and a renamed or removed source file can never linger in a player's game.
#
#   ruby tools/build.rb                     # dist/<game>/ for every game
#   ruby tools/build.rb --zip               # the same, stamped with version.json's version, plus each game's zip, its
#                                           # signed update package (draft-connector-<game>.update, for the title
#                                           # menu's updater, core/install.rb) and dist/notes.md (that version's
#                                           # CHANGELOG section and how to install)
#
# The packages are signed with UPDATE_SIGNING_KEY (an RSA private key, PEM, the release workflow's secret); --zip
# stops without it, so no release ever ships an update the games would refuse.
# Options: --out DIR (default dist); --check-key only checks UPDATE_SIGNING_KEY (the release runs it first). The zips hold exactly what a player unzips into the game's folder. The release
# workflow writes version.json and the CHANGELOG section (scripts/release.py), then runs the --zip build.
require 'fileutils'
require 'json'
require 'openssl'

ROOT = File.expand_path('..', __dir__)

# Per game: the sources in load order (the game's facts first, then the shared core, then its hooks), where the built
# script goes and which asset folders go where, all relative to the game's folder.
GAMES = {
  'rejuvenation' => {
    title: 'Pokemon Rejuvenation',
    sources: %w[core/hook.rb games/rebornverse/game.rb games/rejuvenation/game.rb core/http.rb core/tracker.rb core/deaths.rb core/roster.rb core/limits.rb core/update.rb core/gifts.rb
                core/install.rb core/watch.rb games/rejuvenation/battle.rb core/marks.rb games/rebornverse/marks.rb
                games/rejuvenation/marks.rb games/rebornverse/watch.rb games/rejuvenation/watch.rb
                core/kills.rb games/rebornverse/kills.rb games/rebornverse/install.rb],
    # Rejuvenation loads patch/Mods/*.rb in name order; zzzz_ sorts after every other mod (the Aura pack's zzz_ and
    # zzz_zzz_ files included), so its hooks wrap theirs.
    script: 'patch/Mods/zzzz_draft_connector.rb',
    assets: { 'assets/Graphics' => 'patch/Graphics', 'assets/banner/Graphics' => 'patch/Graphics' },
    install: 'unzip it into the game folder (next to `Game.exe`).'
  },
  'reborn' => {
    title: 'Pokemon Reborn',
    sources: %w[core/hook.rb games/rebornverse/game.rb games/reborn/game.rb core/http.rb core/tracker.rb core/deaths.rb core/roster.rb core/limits.rb core/update.rb core/gifts.rb
                core/install.rb core/watch.rb games/reborn/battle.rb core/marks.rb games/rebornverse/marks.rb
                games/reborn/marks.rb games/rebornverse/watch.rb games/reborn/watch.rb core/kills.rb games/rebornverse/kills.rb
                games/rebornverse/install.rb core/eggs.rb games/reborn/eggs.rb],
    # Reborn loads patch/Mods/*.rb in name order once its own scripts are in (ClientData.rb, startup); zzzz_ sorts
    # after the AllGen mod's own files. A customised AllGen can add files that sort later (zzzzz_...): a later alias
    # wraps the connector's hook (core/hook.rb), as long as nothing later replaces the same methods outright.
    script: 'patch/Mods/zzzz_draft_connector.rb',
    assets: { 'assets/Graphics' => 'patch/Graphics', 'assets/banner/Graphics' => 'patch/Graphics' },
    install: 'unzip it into the game folder (next to `Game.exe`).'
  },
  'tectonic' => {
    title: 'Pokemon Tectonic',
    sources: %w[core/hook.rb games/tectonic/game.rb core/http.rb core/tracker.rb core/deaths.rb core/roster.rb core/limits.rb core/update.rb core/gifts.rb
                core/install.rb core/watch.rb games/tectonic/battle.rb core/marks.rb games/tectonic/marks.rb
                games/tectonic/watch.rb core/kills.rb games/tectonic/kills.rb games/tectonic/install.rb],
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
    "# draft bot and keeps undrafted Pokemon out of battle. Built from macbrack/pk-draft-connector by\n" \
    "# tools/build.rb; edit the sources there, never this file.\n\n" \
    "DRAFT_CONNECTOR_VERSION = #{version.dump} unless defined?(DRAFT_CONNECTOR_VERSION)\n" \
    "DRAFT_CONNECTOR_GAME = #{game.dump} unless defined?(DRAFT_CONNECTOR_GAME)\n\n#{parts.join("\n")}"
end

# Tectonic's plugin description (Essentials' PluginManager reads Name, Version, Requires, Credits).
def meta_for(version)
  "Name      = Draft Connector\nVersion   = #{version}\nRequires  = Chasm Modding Base\n" \
    "Credits   = macbrack/pk-draft-connector\n"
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

# A game's update package (core/install.rb, `unpack`, reads it): the header naming the game, the version and each
# file of its built folder with its size and SHA-256, the header's RSA signature (PKCS#1 v1.5, SHA-256) by `key`, then
# each file's bytes as base64, one line each. Text only, so an engine whose HTTP client takes only text can fetch it.
def package(dir, game, version, key)
  files = Dir.glob('**/*', base: dir).sort.select { |f| File.file?(File.join(dir, f)) }
  data = files.map { |f| File.binread(File.join(dir, f)) }
  head = +"draft-connector-update v1\ngame #{game}\nversion #{version}\n"
  files.zip(data) { |f, d| head << "file #{f} #{d.bytesize} #{OpenSSL::Digest::SHA256.hexdigest(d)}\n" }
  head = head.b
  sig = key.sign(OpenSSL::Digest::SHA256.new, head)
  head + "signature #{[sig].pack('m0')}\n".b + data.map { |d| "data #{[d].pack('m0')}\n" }.join.b
end

# The release key the games check packages against: KEY_N in core/install.rb.
def games_key
  text = File.read(File.join(ROOT, 'core/install.rb'), encoding: 'utf-8')
  text[/KEY_N = %w\[(.*?)\]\.join\.hex/m, 1].to_s.split.join.hex
end

# UPDATE_SIGNING_KEY, refused unless it's the private half of the games' key: a package signed by any other would be
# refused by every game.
def signing_key(pem = ENV['UPDATE_SIGNING_KEY'].to_s)
  abort_with('UPDATE_SIGNING_KEY is not set: the update packages must be signed') if pem.strip.empty?
  key = OpenSSL::PKey::RSA.new(pem)
  abort_with('UPDATE_SIGNING_KEY is not an RSA private key') unless key.private?
  abort_with("UPDATE_SIGNING_KEY isn't the key the games check (KEY_N in core/install.rb)") unless key.n.to_i == games_key
  key
rescue OpenSSL::PKey::PKeyError => e
  abort_with("UPDATE_SIGNING_KEY: #{e.message}")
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
  if args.delete('--check-key')   # the release checks the secret before it tags anything
    signing_key
    exit(puts('build: UPDATE_SIGNING_KEY matches the games\' key') || 0)
  end
  abort_with("unknown arguments: #{args.join(' ')} (the version comes from version.json)") unless args.empty?
  version = zip ? release_version : 'dev'
  abort_with("version.json: not a version: #{version}") unless version.match?(/\A(\d+\.\d+\.\d+|dev)\z/)
  key = zip ? signing_key : nil
  FileUtils.mkdir_p(out)
  File.write(File.join(out, 'notes.md'), notes_for(version)) if zip
  GAMES.each do |game, spec|
    dir = build(game, spec, out, version)
    next puts("build: #{dir}") unless zip
    archive = File.join(out, "draft-connector-#{game}.zip")
    FileUtils.rm_f(archive)
    Dir.chdir(dir) { system('zip', '-qrX', archive, '.') || abort_with("zip failed for #{game}") }
    puts "build: #{archive}"
    update = File.join(out, "draft-connector-#{game}.update")
    File.binwrite(update, package(dir, game, version, key))
    puts "build: #{update}"
  end
end
