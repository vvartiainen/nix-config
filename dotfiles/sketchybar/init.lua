local sbar = require("sketchybar")

package.path = os.getenv("CONFIG_DIR") .. "/?.lua;" .. package.path

sbar.begin_config()
require("items.spaces")
require("items.front_app")
sbar.end_config()

-- Finish adding the shell widgets and brackets before the event loop's initial update.
assert(os.execute('/bin/bash "$CONFIG_DIR/setup-items.sh"'))
sbar.event_loop()
