# Loads the built Rejuvenation script the way the game does, over the few base-game names it needs at load time.
# Tests then define stand-ins for the classes it hooks, as the base game would have them, and call DraftHook.install
# to put the hooks on them (in the game they're in place before the connector loads).
require_relative 'check'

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

REJUV_DIR, REJUV_SCRIPT = build_for_test('rejuvenation')

# Scripts/ScriptLoader.rb: loadScript evals each mod with eval(code, nil, file) inside a top-level method.
def draft_test_load_script(file)
  eval(File.read(file, encoding: 'utf-8'), nil, file)
end
draft_test_load_script(REJUV_SCRIPT)
