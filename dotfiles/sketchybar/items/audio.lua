local sbar = require("sketchybar")
local colors = require("colors")

local volume = sbar.add("item", "volume", {
	position = "right",
	icon = { color = colors.PEACH },
	label = { color = colors.SKY, width = 43 },
	padding_left = 2,
	padding_right = 2,
})

local function show_volume(level)
	local icon = "􀊣"
	if level >= 60 then
		icon = "􀊩"
	elseif level >= 30 then
		icon = "􀊥"
	elseif level > 0 then
		icon = "􀊡"
	end
	volume:set({ icon = { string = icon }, label = { string = level .. "%" } })
end

local revision = 0
volume:subscribe("volume_change", function(env)
	local level = tonumber(env.INFO)
	if level then
		revision = revision + 1
		show_volume(level)
	end
end)
volume:subscribe("forced", function()
	revision = revision + 1
	local request = revision
	sbar.exec("osascript -e 'output volume of (get volume settings)'", function(output, status)
		local level = tonumber(output)
		if request == revision and status == 0 and level then
			show_volume(level)
		end
	end)
end)
