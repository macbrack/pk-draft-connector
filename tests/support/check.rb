# What every test file shares: `check`, a built game script loaded the way that game loads it, and clean-up.
require 'tmpdir'
require_relative '../../tools/build'

def _INTL(fmt, *a) fmt.gsub(/\{(\d)\}/) { a[$1.to_i - 1].to_s } end

TEST_BUILD = Dir.mktmpdir('draft-connector')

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
  puts $fails.empty? ? "all passed" : "#{$fails.size} failed"
  exit($fails.empty? ? 0 : 1)
end
