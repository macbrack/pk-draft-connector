# What every test file shares: `check`, a built game script loaded the way that game loads it, and clean-up.
require 'tmpdir'
require_relative '../../tools/build'

def _INTL(fmt, *a) fmt.gsub(/\{(\d)\}/) { a[$1.to_i - 1].to_s } end

TEST_BUILD = Dir.mktmpdir('draft-connector')
TEST_GAME = Dir.mktmpdir('draft-connector-game')
Dir.chdir(TEST_GAME)   # the game's folder: what the connector writes beside it stays out of the repo

# Builds `game` into a temporary folder; its folder and its script's path.
def build_for_test(game)
  dir = build(game, GAMES[game], TEST_BUILD, 'test')
  [dir, File.join(dir, GAMES[game][:script])]
end

$fails = []
def check(name, ok, detail = "")
  puts "#{ok ? 'PASS' : 'FAIL'} #{name} #{detail}".rstrip
  $fails << name unless ok
end
at_exit do
  FileUtils.rm_rf(TEST_BUILD)
  FileUtils.rm_rf(TEST_GAME)
  # an error that stopped the file early fails it: the checks after it never ran
  $fails << "#{$!.class}: #{$!.message}" if $! && !$!.is_a?(SystemExit)
  puts $fails.empty? ? "all passed" : "#{$fails.size} failed"
  exit($fails.empty? ? 0 : 1)
end

# The game's save (`save`, called with whether it succeeds) tells the tracker to claim a link only when it worked,
# and hands the game the save's own answer.
def check_save_claims(how, &save)
  claims = 0
  DraftTracker.singleton_class.send(:alias_method, :__saved_for_test, :saved)
  DraftTracker.define_singleton_method(:saved) { claims += 1 }
  check("#{how} that works claims the link", save.call(true) == true && claims == 1)
  check("#{how} that fails claims nothing", save.call(false) == false && claims == 1)
ensure
  DraftTracker.singleton_class.send(:alias_method, :saved, :__saved_for_test)
end
