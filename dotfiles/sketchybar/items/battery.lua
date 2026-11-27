local sbar = require("sketchybar")
local colors = require("colors")

local battery = sbar.add("item", "battery", {
	position = "right",
	update_freq = 120,
	icon = { color = colors.GREEN },
	label = { color = colors.SKY, width = 43 },
	padding_left = 2,
	padding_right = 2,
})

battery:subscribe({ "routine", "forced", "system_woke", "power_source_change" }, function()
	sbar.exec("pmset -g batt", function(output, status)
		local percentage = status == 0 and tonumber(output:match("(%d+)%%"))
		if not percentage then
			return
		end

		local icon, color = "􀛪", colors.RED
		if output:find("AC Power", 1, true) then
			icon, color = "􀢋", colors.GREEN
		elseif percentage >= 90 then
			icon, color = "􀛨", colors.GREEN
		elseif percentage >= 60 then
			icon, color = "􀺸", colors.GREEN
		elseif percentage >= 30 then
			icon, color = "􀺶", colors.GREEN
		elseif percentage >= 10 then
			icon, color = "􀛩", colors.YELLOW
		end
		battery:set({ icon = { string = icon, color = color }, label = { string = percentage .. "%" } })
	end)
end)
