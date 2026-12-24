-- A single status slot per Yazi instance. A newer open supersedes old replies.
local frames = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
local update = ya.sync(function(st, token, action, tick)
	if action == "start" then
		if not st.installed then
			Status:children_add(function()
				return st.text or ""
			end, 100, Status.RIGHT)
			st.installed = true
		end
		st.token, st.message, st.silent = token, "Opening PDF…", 0
	elseif st.token ~= token then
		return false
	elseif action == "tick" then
		st.silent = st.silent + 1
		if st.silent >= 100 then
			action = "timeout"
		end
	else
		st.silent = 0
	end
	if action == "done" or action == "error" or action == "timeout" or action == "cancel" then
		st.token, st.text = nil, nil
		ui.render()
		if action ~= "cancel" then
			local ok = action == "done"
			ya.notify({
				title = "PDF",
				content = ok and "Sent to Mac viewer" or (action == "timeout" and "No response from Mac" or "Open failed — press o to retry"),
				level = ok and "info" or "warn",
				timeout = ok and 1.5 or 4,
			})
		end
		return false
	elseif action:match("^retry[234]$") then
		st.message = "Retrying PDF " .. action:sub(-1) .. "/4…"
	elseif tonumber(action) then
		local pct = math.max(0, math.min(100, tonumber(action)))
		local n = math.floor(pct / 10)
		st.message = "PDF " .. ("█"):rep(n) .. ("░"):rep(10 - n) .. " " .. pct .. "%"
	end
	st.text = " " .. frames[tick % #frames + 1] .. " " .. st.message .. " "
	ui.render()
	return true
end)

return {
	entry = function(_, job)
		local action, token = job.args[1], job.args[2]
		if not token or not update(token, action, 0) or action ~= "start" then
			return
		end
		local tick = 0
		while true do
			ya.sleep(0.12)
			tick = tick + 1
			if not update(token, "tick", tick) then
				return
			end
		end
	end,
}
