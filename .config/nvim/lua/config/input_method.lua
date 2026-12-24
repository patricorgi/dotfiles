local api = vim.api
local macism = vim.fn.stdpath("data") .. "/macism-4"
if vim.fn.executable(macism) ~= 1 then
	macism = vim.fn.exepath("macism")
end
if macism == "" or #api.nvim_list_uis() == 0 then
	return
end

local english = "com.apple.keylayout.ABC"
local chinese = "com.apple.inputmethod.SCIM.Shuangpin"

-- The insertion point is between bytes. Inspect the character on its left,
-- distinguishing the end of a closed expression from its interior.
local function typst_code(row, col, left)
	local parser = vim.treesitter.get_parser(0, "typst", { error = false })
	if not parser then
		return false
	end
	local tree = parser:parse({ row, row + 1 })[1]
	local root = tree:root()
	local pos = math.max(0, col - 1)
	local node = root:named_descendant_for_range(row, pos, row, col)
	-- Unfinished expressions often exclude trailing whitespace from ERROR.
	if node == root and (col == 0 or left:match("%s$")) then
		local line = row
		local prefix = left:gsub("%s+$", "")
		if prefix == "" and row > 0 then
			line = row - 1
			prefix = vim.fn.getline(row):gsub("%s+$", "")
		end
		if prefix ~= "" then
			local p = #prefix - 1
			local prior = root:named_descendant_for_range(line, p, line, p + 1)
			while prior and prior:type() ~= "ERROR" do
				prior = prior:parent()
			end
			node = prior
		end
	end
	while node do
		local kind = node:type()
		local start_row, start_col = node:start()
		local r, c = node:end_()
		local at_end = r == row and c == col
		if row == start_row and col == start_col then
			-- Before an opening delimiter, use the enclosing context.
		elseif kind == "content" then
			if not (at_end and left:sub(-1) == "]") then
				return false
			end
		elseif kind == "math" or kind == "raw_span" or kind == "raw_blck" then
			if not at_end or node:has_error() then
				return true
			end
		elseif kind == "code" then
			return not at_end or not left:match("[%)%]};]$")
		elseif kind == "ERROR" then
			-- While typing #figure(caption: [... or $..., closing tokens
			-- do not exist yet. Use the most recent opening token.
			for i = node:child_count() - 1, 0, -1 do
				local child = node:child(i)
				local y, x = child:start()
				if y < row or (y == row and x < col) then
					local token = child:type()
					if token == "[" then
						return false
					elseif token == "#" or token == "$" or token == "`" then
						return true
					end
				end
			end
		end
		node = node:parent()
	end
	return false
end

local function latex_code(left)
	if left == "" and api.nvim_get_current_line():match("^[%$\\]") then
		return false
	end
	if left:match("\\[a-zA-Z@]*$") or left:match("\\begin{[^}]*$") or left:match("\\end{[^}]*$") then
		return true
	end
	if left:match("\\end{[^}]+}$") then
		return false
	end
	local ok, mathzone = pcall(vim.fn["vimtex#syntax#in_mathzone"])
	return ok and mathzone == 1
end

local function writing(ft)
	return ft == "typst" or ft == "tex" or ft == "plaintex"
end

-- A buffer number denotes its remembered input source; false forces ABC.
-- Only cross a boundary once, even when completion generates more events.
local active, wanted, busy
local function run(args, done)
	busy = true
	vim.system(args, { text = true, timeout = 1500 }, vim.schedule_wrap(function(result)
		busy = false
		if result.code ~= 0 then
			local message = vim.trim(result.stderr or "")
			vim.notify_once("macism: " .. (message ~= "" and message or "switch failed"), vim.log.levels.WARN)
		end
		done(result.code == 0 and vim.trim(result.stdout or "") or nil)
	end))
end

local function sync()
	if busy or active == wanted then
		return
	end
	local previous = active
	if previous and api.nvim_buf_is_valid(previous) then
		run({ macism }, function(id)
			if id and id ~= "" and api.nvim_buf_is_valid(previous) then
				vim.b[previous].prose_im = id
			end
			active = nil
			sync()
		end)
		return
	end
	if wanted and not api.nvim_buf_is_valid(wanted) then
		wanted = false
	end
	local target = wanted
	local id = english
	if target then
		id = vim.b[target].prose_im or (writing(vim.bo[target].filetype) and chinese or english)
	end
	-- macism 4 asks the focused app directly. Zero disables its temporary
	-- focus-stealing window if the application does not support that request.
	run({ macism, id, "0" }, function(result)
		active = nil
		if result ~= nil and wanted == target then
			active = target
		elseif wanted ~= target then
			sync()
		end
	end)
end

local function request(target)
	if target == wanted then
		return
	end
	wanted = target
	sync()
end

local function update()
	if not vim.fn.mode():match("^[iR]") then
		return
	end
	local target = false
	local ft = vim.bo.filetype
	if writing(ft) then
		local row, col = unpack(api.nvim_win_get_cursor(0))
		local left = api.nvim_get_current_line():sub(1, col)
		local code
		if ft == "typst" then
			code = typst_code(row - 1, col, left)
		else
			code = latex_code(left)
		end
		if not code then
			target = api.nvim_get_current_buf()
		end
	elseif vim.bo.buftype == "" then
		-- Other files start in ABC but remember a manual switch to Shuangpin.
		target = api.nvim_get_current_buf()
	end
	request(target)
end

local group = api.nvim_create_augroup("InputMethod", { clear = true })
-- InsertEnter still reports Normal mode; VimTeX needs the actual Insert mode.
api.nvim_create_autocmd("ModeChanged", {
	group = group,
	pattern = "*:[iR]*",
	callback = update,
})
api.nvim_create_autocmd({ "CursorMovedI", "TextChangedI" }, {
	group = group,
	callback = function()
		if writing(vim.bo.filetype) then
			update()
		end
	end,
})
api.nvim_create_autocmd({ "VimEnter", "InsertLeave", "CmdlineLeave" }, {
	group = group,
	callback = function(ev)
		-- A manual switch in a formula or command line must also reset on Esc.
		if wanted == false and not busy and ev.event ~= "VimEnter" then
			active, wanted = nil, nil
		end
		request(false)
	end,
})
