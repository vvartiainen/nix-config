local sbar = require("sketchybar")
local colors = require("colors")

local ram = sbar.add("item", "ram", {
	position = "right",
	update_freq = 5,
	icon = { string = ":ram:", font = "sketchybar-app-font:Regular:16.0", color = colors.GREY },
	label = { color = colors.SKY, width = 43 },
	padding_left = 2,
	padding_right = 2,
})
ram:subscribe({ "routine", "forced" }, function()
	sbar.exec("LC_ALL=C memory_pressure", function(output, status)
		local free = status == 0 and tonumber(output:match("System%-wide memory free percentage:%s*(%d+)%%"))
		if free then
			ram:set({ label = { string = (100 - free) .. "%" } })
		end
	end)
end)

local cpu = sbar.add("item", "cpu", {
	position = "right",
	update_freq = 5,
	icon = { string = "􀧓", color = colors.GREY },
	label = { color = colors.SKY, width = 43 },
	padding_right = 2,
})
cpu:subscribe({ "routine", "forced" }, function()
	sbar.exec("sysctl -n hw.ncpu && LC_ALL=C ps -A -o %cpu=", function(output, status)
		if status ~= 0 then
			return
		end
		local cores, usage = output:match("^(%d+)\n(.*)")
		cores = tonumber(cores)
		if not cores or cores == 0 then
			return
		end
		local total = 0
		for value in usage:gmatch("%S+") do
			total = total + (tonumber(value) or 0)
		end
		cpu:set({ label = { string = string.format("%.0f%%", total / cores) } })
	end)
end)
