# Loads the built Rejuvenation script the way the game does, over the few base-game names it needs at load time.
# Tests then define stand-ins for the classes it hooks, as the base game would have them (the hooks are prepends, so
# a class defined afterwards still runs under them).
require 'tmpdir'
require_relative '../../tools/build'

def _INTL(fmt, *a) fmt.gsub(/\{(\d)\}/) { a[$1.to_i - 1].to_s } end

# Scripts/MenuHandlers.rb, without the colour tags.
module MenuHandlers
  @@registry = {}
  def self.add(menu_id, option_id, name:, helptext: nil, order:, color: nil, condition: nil, effect:)
    (@@registry[menu_id] ||= {})[option_id] = { name: name, order: order, condition: condition, effect: effect }
  end
  def self.build(menu_id, *args)
    shown = (@@registry[menu_id] || {}).sort_by { |_, v| v[:order] || 99999 }
                                        .select { |_, v| v[:condition].nil? || v[:condition].call(*args) }
    [shown.map { |_, v| v[:name].call(*args) }, shown.map { "" }, shown.map { |_, v| v[:effect] }]
  end
end

REJUV_BUILD = Dir.mktmpdir('draft-connector')
REJUV_DIR = build('rejuvenation', GAMES['rejuvenation'], REJUV_BUILD, 'test')
REJUV_SCRIPT = File.join(REJUV_DIR, GAMES['rejuvenation'][:script])

# Scripts/ScriptLoader.rb: loadScript evals each mod with eval(code, nil, file) inside a top-level method.
def draft_test_load_script(file)
  eval(File.read(file, encoding: 'utf-8'), nil, file)
end
draft_test_load_script(REJUV_SCRIPT)

$fails = []
def check(name, ok, detail = "")
  puts "#{ok ? 'PASS' : 'FAIL'} #{name} #{detail}".rstrip
  $fails << name unless ok
end
at_exit do
  FileUtils.rm_rf(REJUV_BUILD)
  puts $fails.empty? ? "all passed" : "#{$fails.size} failed"
  exit($fails.empty? ? 0 : 1)
end
