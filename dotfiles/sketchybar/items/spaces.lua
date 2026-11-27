local sbar = require("sketchybar")
local colors = require("colors")
local app_icon = require("app_icons")

local spaces = {}
for sid = 1, 10 do
	local space = sbar.add("space", "space." .. sid, {
		position = "left",
		space = sid,
		padding_left = sid == 1 and 2 or 5,
		padding_right = 1,
		icon = {
			string = tostring(sid),
			color = colors.SKY,
			padding_left = 8,
		},
		label = {
			font = "sketchybar-app-font:Regular:16.0",
			color = colors.MAUVE,
			padding_left = 8,
			padding_right = 12,
			y_offset = -1,
		},
		background = { color = colors.MANTLE },
	})
	spaces[sid] = space

	space:subscribe({ "space_change", "forced" }, function(env)
		space:set({ background = { drawing = env.SELECTED == "true" } })
	end)
end

local separator = sbar.add("item", "space_separator", {
	position = "left",
	icon = { string = "􀆊", color = colors.GREEN, padding_left = 4 },
	label = { drawing = false },
	background = { drawing = false },
})

separator:subscribe("space_windows_change", function(env)
	local info = env.INFO
	if type(info) ~= "table" or type(info.apps) ~= "table" then
		return
	end

	local space = spaces[tonumber(info.space)]
	if not space then
		return
	end

	local apps = {}
	for app in pairs(info.apps) do
		apps[#apps + 1] = app
	end
	table.sort(apps)

	local icons = {}
	for index, app in ipairs(apps) do
		icons[index] = app_icon(app)
	end
	local label = #icons > 0 and table.concat(icons, " ") or "—"
	space:set({ label = { string = label } })
end)
