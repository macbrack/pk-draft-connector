# DraftHook (core/hook.rb): the one way the connector wraps a game's method. A hook must keep working whatever the
# games' mods do around it: alias it later, prepend it earlier, or load everything again on an F12 reset.
require_relative 'support/check'
HOOK = File.expand_path('../core/hook.rb', __dir__)
load HOOK

class Scene   # a game class with a method three hooks wrap
  def update(n) $log << [:game, n]; n end
end
DraftHook.around('Scene', :update, :a) { |game, n| $log << :a; game.call(n) }
DraftHook.around('Scene', :update, :b) { |game, n| $log << :b; game.call(n) + 1 }
$log = []
check("several hooks on one method each run once, the last declared outermost, the game's answer passed back",
      Scene.new.update(1) == 2 && $log == [:b, :a, [:game, 1]])

class Scene   # a mod loaded later wraps it by alias, as the games' mods do
  alias mod_old_update update
  def update(n) $log << :mod; mod_old_update(n) end
end
$log = []
check("a mod that aliases it later wraps the hooks, nothing recurses", Scene.new.update(1) == 2 &&
      $log == [:mod, :b, :a, [:game, 1]])

# An F12 reset: the scripts run again in the same Ruby. The game defines the method afresh, the mod wraps it again,
# then the connector loads again and declares the same hooks.
def f12
  Scene.class_eval do
    def update(n) $log << [:game, n]; n end
    alias mod_old_update update
    def update(n) $log << :mod; mod_old_update(n) end
  end
  load HOOK
  DraftHook.around('Scene', :update, :a) { |game, n| $log << :a; game.call(n) }
  DraftHook.around('Scene', :update, :b) { |game, n| $log << :b; game.call(n) + 1 }
end
f12
$log = []
check("after an F12 reset each hook is on once again, around the mod", Scene.new.update(1) == 2 &&
      $log == [:b, :a, :mod, [:game, 1]])
load HOOK   # a reset where the game doesn't define the method again: the hooks already on stay, not doubled
DraftHook.around('Scene', :update, :a) { |game, n| $log << :a; game.call(n) }
DraftHook.around('Scene', :update, :b) { |game, n| $log << :b; game.call(n) + 1 }
DraftHook.install
$log = []
check("a reset that leaves the method alone puts nothing on twice", Scene.new.update(1) == 2 &&
      $log == [:b, :a, :mod, [:game, 1]])

# Another mod prepended the method first (Rejuvenation's Aura pack prepends many): an alias there would loop, so the
# hook is prepended too.
module Aura
  def refresh; $log << :aura; super; end
end
class Box
  prepend Aura
  def refresh; $log << :game; :done; end
end
DraftHook.around('Box', :refresh, :marks) { |game| r = game.call; $log << :marks; r }
$log = []
check("on a method another mod prepended, the hook is prepended too and both run",
      Box.new.refresh == :done && $log == [:aura, :game, :marks])

# The engine's top-level methods are private methods of Object; module functions are wrapped on the singleton.
def pbSave(safe = false) safe ? :safe : :saved end
DraftHook.around('Object', :pbSave, :tracker) { |game, *args| [:claimed, game.call(*args)] }
check("a top-level method stays private and keeps its arguments", pbSave(true) == [:claimed, :safe] &&
      Object.private_method_defined?(:pbSave) && !Object.public_method_defined?(:pbSave))
module Game
  def self.save(safe: false) safe end
end
DraftHook.around('Game', :save, :tracker, singleton: true) { |game, **kw| [:hooked, game.call(**kw)] }
check("a module function is wrapped, its keywords passed on", Game.save(safe: true) == [:hooked, true])

# A hook body is a method: `return` leaves it, a block given to the game's method is passed on.
class Party
  def each(n) yield n; :looped end
end
DraftHook.around('Party', :each, :roster) do |game, n, &blk|
  return :blocked if n.zero?
  game.call(n, &blk)
end
seen = []
check("`return` in a hook returns from the method", Party.new.each(0) { seen << 0 } == :blocked && seen.empty?)
check("the block reaches the game's method", Party.new.each(3) { |x| seen << x } == :looped && seen == [3])

# A class the game lacks is skipped, and the hook goes on once it appears.
DraftHook.around('Later', :go, :tracker) { |game| [:hooked, game.call] }
check("a class the game doesn't have is skipped", !Object.const_defined?(:Later))
class Later
  def go; :went; end
end
DraftHook.install
DraftHook.install
check("install puts it on once the class appears, and only once", Later.new.go == [:hooked, :went])
