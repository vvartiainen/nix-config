local sbar = require("sketchybar")
local colors = require("colors")

sbar.add("event", "skhd_mode")
local indicator = sbar.add("item", "keyboard_mode", {
	position = "left",
	drawing = false,
	icon = { drawing = false },
	background = { color = colors.SURFACE1 },
	label = { font = "SF Pro:Semibold:12.0", padding_left = 8, padding_right = 8 },
	popup = {
		background = { color = colors.BASE, border_color = colors.SURFACE2, border_width = 1, corner_radius = 7 },
		height = 26,
		y_offset = 6,
	},
	update_freq = 2,
	updates = true,
})

local function row(name, weight, color)
	return sbar.add("item", "keyboard_mode." .. name, {
		position = "popup.keyboard_mode",
		icon = { drawing = false },
		label = { font = "SF Pro:" .. weight .. ":12.0", color = color },
	})
end

local keys = row("keys", "Medium")
local resize = row("resize", "Regular")
local actions = row("actions", "Regular")
local navigation = row("navigation", "Regular", colors.SUBTEXT0)

local modes = {
	window = {
		title = "WINDOW",
		color = colors.BLUE,
		keys = "H J K L  focus    Shift+H J K L  warp",
		resize_keys = "Cmd+HJKL resize 100    Cmd+Shift+HJKL fine 25",
		actions = "B balance    Shift+B BSP    S stack    F zoom    1-6 move + follow",
		navigation = "R resize mode    Esc / Return exit",
	},
	resize = {
		title = "RESIZE",
		color = colors.PEACH,
		keys = "H J K L  resize",
		navigation = "W window mode    Esc / Return exit",
	},
	herdr = {
		title = "HERDR",
		color = colors.TEAL,
		keys = "H / L tabs    J / K agents    Ctrl+HJKL swap pane",
		resize_keys = "Shift+J / K workspaces    1-9 agents    Shift+1-9 tabs",
		actions = "T tab    W workspace    V / Shift+V split    Ctrl+ closes    G Go To    S workspaces",
		navigation = "Esc / Return exit    Right Cmd+Option+Space toggle",
	},
	kitty = {
		title = "KITTY",
		color = colors.GREEN,
		keys = "H / L tabs    J / K windows    1-9 tabs    Ctrl+HJKL swap window",
		resize_keys = "Cmd+HJKL resize    B balance    Shift+H / L move tab    Shift+J / K move window",
		actions = "N window    T tab    Ctrl+ closes    O next layout    Z stack    F tab switcher",
		navigation = "Esc / Return exit    Right Cmd+Option+Space toggle",
	},
	rex = {
		title = "REX",
		color = colors.PEACH,
		keys = "J / K tabs    H / L panes    Ctrl+HJKL focus    1-9 tabs",
		resize_keys = "Cmd+HJKL resize    T tab    N / V split right    Shift+V split down    Z zoom    B balance",
		actions = "Ctrl+T close tab    Ctrl+N / V close pane    G / F palette    S sessions",
		navigation = "Esc / Return exit    Right Cmd+Option+Space toggle",
	},
	zen = {
		title = "ZEN",
		color = colors.MAUVE,
		keys = "H / L workspaces    J / K vertical tabs",
		resize_keys = "N new tab    O address bar    F find",
		actions = "New tabs and search exit mode for typing",
		navigation = "Esc / Return exit    Right Cmd+Option+Space toggle",
	},
}

local function render(mode)
	local hint = modes[mode]
	if not hint then
		indicator:set({ drawing = false, popup = { drawing = false } })
		return
	end
	indicator:set({
		drawing = true,
		label = { string = hint.title, color = hint.color },
		popup = { drawing = true },
	})
	keys:set({ label = { string = hint.keys } })
	resize:set({ drawing = hint.resize_keys ~= nil, label = { string = hint.resize_keys or "" } })
	actions:set({ drawing = hint.actions ~= nil, label = { string = hint.actions or "" } })
	navigation:set({ label = { string = hint.navigation } })
end

local revision = 0
indicator:subscribe({ "routine", "forced", "skhd_mode", "system_woke", "front_app_switched" }, function(env)
	revision = revision + 1
	local request = revision
	local command = '/bin/bash "$HOME/.config/skhd/mode-indicator.sh"'
	if env.SENDER == "front_app_switched" and type(env.INFO) == "string" then
		local app = "'" .. env.INFO:gsub("'", "'\\''") .. "'"
		command = "SENDER=front_app_switched INFO=" .. app .. " " .. command
	end
	sbar.exec(command, function(output, status)
		if request == revision and status == 0 then
			render(output:match("^%s*(%a+)"))
		end
	end)
end)
