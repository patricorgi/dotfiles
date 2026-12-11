vim.pack.add({
	{ src = "https://github.com/nickjvandyke/opencode.nvim" },
})

local function notify(message, level)
	vim.notify(message, level or vim.log.levels.ERROR, { title = "OpenCode" })
end

local function canonical(path)
	return vim.uv.fs_realpath(path) or vim.fs.normalize(path)
end

local insert_prompt = require("plugins.opencode_bridge").insert_prompt

local function ask_opencode(visual, opts)
	-- Snapshot before the input UI changes the current window or visual mode.
	local directory = canonical(vim.fn.getcwd())
	local buf = vim.api.nvim_get_current_buf()
	local filename = vim.api.nvim_buf_get_name(buf)
	local mode = visual and vim.fn.mode() or nil
	if filename == "" then
		if mode ~= "v" and mode ~= "\22" then
			notify("Save this buffer first so OpenCode can reference its full path.")
			return
		end
		filename = "[unnamed buffer]"
	else
		filename = vim.fn.fnamemodify(filename, ":p")
	end
	local selected, location
	if visual then
		local anchor, cursor = vim.fn.getpos("v"), vim.fn.getpos(".")
		if mode ~= "V" then
			selected = vim.fn.getregion(anchor, cursor, {
				type = mode,
				exclusive = vim.o.selection == "exclusive",
			})
		end
		location = string.format(":L%d-L%d", math.min(anchor[2], cursor[2]), math.max(anchor[2], cursor[2]))
		vim.cmd("normal! " .. vim.api.nvim_replace_termcodes("<Esc>", true, false, true))
	end
	local this_context = filename .. (location or "")
	if selected then
		this_context = this_context .. "\n```" .. vim.bo[buf].filetype
			.. "\n" .. table.concat(selected, "\n") .. "\n```"
	end
	vim.ui.input({
		prompt = opts and opts.submit and "Submit OpenCode prompt: " or "Insert into OpenCode prompt: ",
		default = visual and "@this: " or "@buffer: ",
	}, function(input)
		if input and input ~= "" then
			local text = input:gsub("@[%a]+", function(token)
				return token == "@this" and this_context or token == "@buffer" and filename or token
			end)
			insert_prompt(directory, text, opts)
		end
	end)
end

vim.keymap.set("n", "<leader>oa", function()
	ask_opencode(false)
end, { desc = "Insert buffer path into visible OpenCode prompt" })

vim.keymap.set("x", "<leader>oa", function()
	ask_opencode(true)
end, { desc = "Insert selection into visible OpenCode prompt" })

vim.keymap.set({ "n", "x" }, "<leader>oA", function()
	ask_opencode(vim.fn.mode():match("^[vV\22]") ~= nil, { submit = true })
end, { desc = "Submit prompt to nearest OpenCode client" })
