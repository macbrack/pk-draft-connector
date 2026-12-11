# Loads the built Reborn script the way the game does (ClientData.rb's startup: `load` of each patch/Mods/*.rb at the
# top level). Tests then define stand-ins for the classes it hooks, as the base game would have them (the hooks are
# prepends, so a class defined afterwards still runs under them).
require_relative 'check'

REBORN_DIR, REBORN_SCRIPT = build_for_test('reborn')
load REBORN_SCRIPT
