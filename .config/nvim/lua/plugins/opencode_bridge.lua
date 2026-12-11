local M = {}
local uv = vim.uv

local function find_client(directory)
	local uid = uv.os_get_passwd().uid
	local runtime = "/tmp/opencode-nvim-" .. uid
	local missing = "No OpenCode client found in " .. directory .. " or its ancestors. Open OpenCode or run /reload in it."
	local stat = uv.fs_lstat(runtime)
	if not stat then return nil, missing end
	if stat.type ~= "directory" or stat.uid ~= uid or bit.band(stat.mode, 511) ~= 448 then
		return nil, "OpenCode socket directory is not private: " .. runtime
	end

	local candidates = {}
	local entries, err = uv.fs_scandir(runtime)
	if not entries then return nil, err end
	while true do
		local name = uv.fs_scandir_next(entries)
		if not name then break end
		local key, pid = name:match("^(%x+)%-(%d+)%-%x+%.sock$")
		pid = tonumber(pid)
		if key and #key == 24 and pid and pid > 0 and pid < 2^31 and uv.kill(pid, 0) then
			local path = runtime .. "/" .. name
			local socket = uv.fs_lstat(path)
			if socket and socket.type == "socket" and socket.uid == uid then
				candidates[key] = candidates[key] or {}
				table.insert(candidates[key], path)
			end
		end
	end

	while true do
		local matches = candidates[vim.fn.sha256(directory):sub(1, 24)]
		if matches then
			if #matches == 1 then return matches[1] end
			return nil, "More than one OpenCode client is open at " .. directory .. ". Close the extra client and try again."
		end
		local parent = vim.fs.dirname(directory)
		if not parent or parent == directory then break end
		directory = parent
	end
	return nil, missing
end

function M.insert_prompt(directory, text, opts)
	local function notify(message, level)
		vim.notify(message, level or vim.log.levels.ERROR, { title = "OpenCode" })
	end
	local path, err = find_client(directory)
	if not path then return notify(err) end
	local submit = opts and opts.submit == true
	local request = vim.json.encode({ text = text, submit = submit or nil }) .. "\n"
	if #request > 1024 * 1024 then return notify("OpenCode draft is larger than 1 MiB.") end

	local pipe, timer = uv.new_pipe(false), uv.new_timer()
	local response, done = "", false
	local function finish(message, level, copy_draft)
		if done then return end
		done = true
		timer:close()
		pipe:close()
		vim.schedule(function()
			if copy_draft then
				local ok, result = pcall(vim.fn.setreg, "+", text, "v")
				if ok and result == 0 and vim.fn.has("clipboard") == 1 then
					return notify("OpenCode prompt is not focused. Draft copied to clipboard.", vim.log.levels.WARN)
				end
				message = message .. " Could not copy the draft to the clipboard."
			end
			notify(message, level)
		end)
	end
	timer:start(3000, 0, function()
		finish("OpenCode did not acknowledge the draft. Check the composer before retrying.")
	end)
	pipe:connect(path, function(connect_err)
		if done then return end
		if connect_err then return finish("Cannot reach the OpenCode client: " .. connect_err) end
		pipe:read_start(function(read_err, chunk)
			if done then return end
			if read_err or not chunk then return finish("OpenCode disconnected before acknowledging the draft.") end
			response = response .. chunk
			if #response > 4096 then return finish("Invalid OpenCode reply.") end
			local line = response:match("^([^\n]*)\n")
			if not line then return end
			local ok, reply = pcall(vim.json.decode, line)
			if not ok or type(reply) ~= "table" then return finish("Invalid OpenCode reply.") end
			if reply.ok == true then
				if submit then
					if reply.submit_requested then
						return finish("Requested submission in OpenCode", vim.log.levels.INFO)
					end
					return finish("Draft inserted but not submitted. Run /reload in OpenCode to update the bridge.")
				end
				return finish("Inserted into the OpenCode draft (not submitted)", vim.log.levels.INFO)
			end
			local focus_error = reply.error == "Focus the normal OpenCode prompt and try again."
			finish(type(reply.error) == "string" and reply.error or "OpenCode refused the draft.", nil, focus_error and not submit)
		end)
		pipe:write(request, function(write_err)
			if write_err then finish("Could not write the draft: " .. write_err) end
		end)
	end)
end

return M
