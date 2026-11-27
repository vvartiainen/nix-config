local sbar = require("sketchybar")
local colors = require("colors")

sbar.add("event", "mic_toggle")
local mic = sbar.add("item", "mic", {
	position = "right",
	update_freq = 10,
	icon = { font = "sketchybar-app-font:Regular:16.0" },
	label = { drawing = false },
	padding_left = 2,
	padding_right = 2,
})

local function show_mic(level)
	if level == nil then
		mic:set({ drawing = false })
		return
	end
	mic:set({
		drawing = true,
		icon = { string = level > 0 and ":mic_on:" or ":mic_off:", color = level > 0 and colors.TEXT or colors.RED },
	})
end

local saved_volume_path = (os.getenv("XDG_CACHE_HOME") or os.getenv("HOME") .. "/.cache") .. "/sketchybar/mic_volume"
local function saved_mic_level()
	local file = io.open(saved_volume_path, "r")
	if file then
		local level = tonumber(file:read("l"))
		file:close()
		if level and level >= 1 and level <= 100 and level % 1 == 0 then
			return level
		end
	end
	return 75
end

local function exec_mic(command, callback)
	-- The packaged SbarLua reports a failed fork without scheduling a callback.
	if sbar.exec(command, callback) == false then
		callback("", 1)
	end
end

local busy, queued_toggles = false, 0
local function refresh_mic()
	if busy then
		return
	end
	busy = true
	local toggle = queued_toggles > 0
	if toggle then
		queued_toggles = queued_toggles - 1
	end

	local function finish(level)
		show_mic(level)
		busy = false
		if queued_toggles > 0 then
			refresh_mic()
		end
	end

	exec_mic("osascript -e 'input volume of (get volume settings)'", function(output, status)
		local level = status == 0 and tonumber(output:match("^%s*(%d+)%s*$")) or nil
		if not level or not toggle then
			finish(level)
			return
		end

		local target = level == 0 and saved_mic_level() or 0
		local command = string.format("osascript -e 'set volume input volume %d'", target)
		if level > 0 then
			command = string.format(
				[=[cache="${XDG_CACHE_HOME:-$HOME/.cache}/sketchybar"
mkdir -p "$cache" && printf '%%s\n' %d > "$cache/mic_volume" && ]=],
				level
			) .. command
		end
		exec_mic(command, function(_, set_status)
			finish(set_status == 0 and target or level)
		end)
	end)
end

mic:subscribe({ "routine", "forced" }, refresh_mic)
mic:subscribe({ "mouse.clicked", "mic_toggle" }, function()
	queued_toggles = queued_toggles + 1
	refresh_mic()
end)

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
