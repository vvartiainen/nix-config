local icons = require("icon_map")

icons["T3 Code (Beta)"] = icons["T3 Code"]

return function(app)
	return icons[app] or ":default:"
end
