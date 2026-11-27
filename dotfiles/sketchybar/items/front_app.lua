local sbar = require("sketchybar")
local colors = require("colors")
local app_icon = require("app_icons")

local front_app = sbar.add("item", "front_app", {
	position = "left",
	background = { color = colors.SURFACE1 },
	icon = {
		color = colors.MAUVE,
		font = "sketchybar-app-font:Regular:16.0",
		padding_left = 8,
	},
	label = { color = colors.SKY, padding_right = 8 },
	padding_right = 2,
})

local function show_app(app)
	front_app:set({
		label = { string = app },
		icon = { string = app_icon(app) },
	})
end

local revision = 0
front_app:subscribe("front_app_switched", function(env)
	if type(env.INFO) == "string" then
		revision = revision + 1
		show_app(env.INFO)
	end
end)

front_app:subscribe("forced", function()
	revision = revision + 1
	local request = revision
	-- A forced update has no app name. Ignore the result if the user switches
	-- apps while lsappinfo runs.
	sbar.exec([=[lsappinfo info "$(lsappinfo front)" | sed -n '1s/^"\(.*\)" ASN:.*/\1/p']=], function(output, status)
		if request == revision and status == 0 and type(output) == "string" then
			local app = output:match("^[^\r\n]+")
			if app then
				show_app(app)
			end
		end
	end)
end)
