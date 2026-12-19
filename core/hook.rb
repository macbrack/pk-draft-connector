# DraftHook: how the connector wraps a method of the game, the one way every hook goes on.
#
#   DraftHook.around('PokemonDataBox', :refresh, :marks) do |game, loopstop = false|
#     game.call(loopstop)   # the game's own refresh
#     ...
#   end
#
# The block runs as the method (self is the game's object, `return` returns from it, its arguments are checked as a
# method's are) and gets the game's own method as `game` (call it with the arguments to pass on; a block given to the
# method is passed on too), then the arguments. The tag names the hook among the connector's others on the same
# method (Scene_Map#update has three); they run in the order declared, the last declared outermost.
#
# Why not simply prepend: the games' mods wrap methods by alias (`alias old_m m; def m; old_m; end`), and an alias
# taken over a prepended method finds the prepended one, whose super is that mod's new method: endless recursion
# (stack level too deep). That happens to any mod loaded after the connector, and to every mod on an F12 reset,
# because mkxp-z then runs every script again in the same Ruby, where the connector's prepends are still in place
# (AllGen's Split Mega and Gigantamax mod did it to the Options screen, Battle_GmaxMove would to the summary pages).
# So the hook goes on by alias, which a later alias, an earlier one and a reset all leave working: a mod's alias then
# takes the connector's wrapper, and on a reset the game's scripts define the method again and the connector, loaded
# again, wraps the new one.
#
# Where another mod has already prepended the same method, wrapping by alias would loop the same way (the copy taken
# is that mod's, whose super finds the wrapper), so there the hook is prepended too, as that mod's is.
#
# A class or method the game doesn't have (or not yet) is skipped; `install` puts on whatever has appeared since (the
# tests run it after defining their stand-ins).
module DraftHook
  @hooks = {}   # [owner name, singleton?, method name] => { tag => body as an UnboundMethod }, in declaration order
  @made ||= {}  # [class, method name] => { wrapper's name => tag }: every wrapper put on, kept over a reset

  class << self
    # Declares a hook and puts it on at once. `owner` names the class or module (a String, so one the game lacks is
    # simply skipped); `singleton: true` wraps a module function (Game.save) instead of an instance method.
    def around(owner, name, tag, singleton: false, &body)
      holder = Module.new
      holder.send(:define_method, :run, &body)   # a method's semantics, bound to the game's object at each call
      key = [owner, singleton, name]
      (@hooks[key] ||= {})[tag] = holder.instance_method(:run)
      put_on(key)
    end

    # Puts on every declared hook whose method exists now and isn't wrapped yet.
    def install
      @hooks.each_key { |key| put_on(key) }
    end

    private

    def put_on(key)
      owner_name, singleton, name = key
      owner = target(owner_name, singleton)
      return unless owner && (owner.method_defined?(name) || owner.private_method_defined?(name))
      hooks = @hooks[key]
      ahead = owner.ancestors.take_while { |a| a != owner }   # modules prepended to it
      if ahead.include?(owner.instance_method(name).owner)
        hooks.each { |tag, body| prepend_layer(owner, name, tag, body) }
        return
      end
      have = chain(owner, name)
      hooks.each { |tag, body| alias_layer(owner, name, tag, body) unless have.include?(tag) }
    end

    def target(owner_name, singleton)
      return nil unless Object.const_defined?(owner_name)
      owner = Object.const_get(owner_name)
      return nil unless owner.is_a?(Module)
      singleton ? owner.singleton_class : owner
    end

    def wrapper(name, tag)
      :"draft_#{tag}_#{name}"
    end

    def inner(name, tag)
      :"draft_#{tag}_game_#{name}"
    end

    # The connector's wrappers on the method now, outermost first: those of an earlier load stay on (and aren't put
    # on twice) unless the game has defined the method again since.
    def chain(owner, name)
      made = @made[[owner, name]] || {}
      found = []
      method = owner.instance_method(name)
      while method.owner == owner && (tag = made[method.original_name]) && !found.include?(tag)
        found << tag
        method = owner.instance_method(inner(name, tag))
      end
      found
    end

    # The method becomes draft_<tag>_<name>, keeping its visibility (the engine's top-level methods are private); what
    # it was is kept as draft_<tag>_game_<name>. The wrapper calls the very method it wrapped, never one by name, so a
    # copy a mod took of it keeps working however the names move later.
    def alias_layer(owner, name, tag, body)
      game = owner.instance_method(name)
      hook = wrapper(name, tag)
      visibility = owner.private_method_defined?(name) ? :private : owner.protected_method_defined?(name) ? :protected : :public
      owner.send(:define_method, hook) do |*args, **kw, &blk|
        body.bind_call(self, ->(*a, **k, &b) { game.bind_call(self, *a, **k, &(b || blk)) }, *args, **kw, &blk)
      end
      owner.send(:alias_method, inner(name, tag), name)
      owner.send(:alias_method, name, hook)
      owner.send(:private, inner(name, tag), hook)
      owner.send(visibility, name)
      (@made[[owner, name]] ||= {})[hook] = tag
    end

    # A module per hooked class and tag, prepended once; its method calls on through super.
    def prepend_layer(owner, name, tag, body)
      @prepended ||= {}
      mod = (@prepended[[owner, tag]] ||= Module.new)
      mod.send(:define_method, name) do |*args, **kw, &blk|
        body.bind_call(self, ->(*a, **k, &b) { super(*a, **k, &(b || blk)) }, *args, **kw, &blk)
      end
      mod.send(:private, name) if owner.private_method_defined?(name)
      owner.prepend(mod) unless owner.ancestors.include?(mod)
    end
  end
end
