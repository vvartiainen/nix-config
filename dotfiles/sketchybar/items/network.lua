local sbar = require("sketchybar")
local colors = require("colors")

local wifi = sbar.add("item", "wifi", {
	position = "right",
	update_freq = 10,
	icon = { font = "sketchybar-app-font:Regular:16.0" },
	label = { drawing = false },
	padding_left = 2,
	padding_right = 2,
})

wifi:subscribe({ "routine", "forced", "wifi_change", "system_woke" }, function()
	-- A default route can use Wi-Fi or Ethernet.
	sbar.exec("route -n get default 2>/dev/null", function(output, status)
		local online = status == 0 and output:find("interface:", 1, true) ~= nil
		wifi:set({
			icon = {
				string = online and ":wifi:" or ":wifi_off:",
				color = online and colors.GREEN or colors.RED,
			},
		})
	end)
end)

local vpn = sbar.add("item", "vpn", {
	position = "right",
	update_freq = 10,
	icon = { font = "Symbols Nerd Font:Regular:16.0" },
	label = { drawing = false },
	padding_left = 2,
	padding_right = 2,
})

vpn:subscribe({ "routine", "forced", "system_woke" }, function()
	sbar.exec("scutil --nc list", function(output, status)
		local connected = status == 0 and output:find("(Connected)", 1, true) ~= nil
		vpn:set({
			icon = {
				string = connected and "󰕥" or "󰦜",
				color = connected and colors.GREEN or colors.GREY,
			},
		})
	end)
end)
