local sbar = require("sketchybar")
local colors = require("colors")

-- A fixed-width clock keeps the other items from moving as the time changes.
local clock = sbar.add("item", "clock", {
	position = "right",
	icon = { drawing = false },
	label = { color = colors.SKY, padding_left = 2, width = 78 },
	padding_left = 4,
})
local calendar = sbar.add("item", "calendar", {
	position = "right",
	icon = { drawing = false },
	label = { color = colors.SKY, padding_right = 2 },
	padding_left = 2,
	padding_right = 0,
	update_freq = 10,
})

calendar:subscribe({ "routine", "forced" }, function()
	local now = os.time()
	calendar:set({ label = { string = os.date("%a %d %b", now) } })
	clock:set({ label = { string = os.date("%I:%M %p", now) } })
end)
