# Loads the built Tectonic plugin the way the game's PluginManager does (eval at the top level, tabs made spaces).
# Tests then define stand-ins for the classes it hooks, as the game's plugins would have them, and call
# DraftHook.install to put the hooks on them (in the game they're in place before the connector loads).
require_relative 'check'

TEC_DIR, TEC_SCRIPT = build_for_test('tectonic')
eval(File.read(TEC_SCRIPT, encoding: 'utf-8').gsub("\t", '  '), TOPLEVEL_BINDING, '[Draft Connector] Draft Connector.rb')
