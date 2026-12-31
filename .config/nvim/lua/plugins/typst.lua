local function setup()
	vim.pack.add({
		{ src = "https://github.com/chomosuke/typst-preview.nvim" },
	})

	local open_cmd = [[osascript -e '
tell application "BetterTouchTool" to execute_assigned_actions_for_trigger "954AB122-3DE2-4D47-864D-734D70412D12"
set targetURL to "%s"
if targetURL ends with "/" then
	set targetURL to text 1 thru -2 of targetURL
end if
tell application "Safari"
	activate
	set foundTab to false
	repeat with w in windows
		repeat with t in tabs of w
			set theURL to (URL of t as text)
			if theURL ends with "/" then
				set theURL to text 1 thru -2 of theURL
			end if
			if theURL is targetURL then
				set current tab of w to t
				set index of w to 1
				set foundTab to true
				exit repeat
			end if
		end repeat
		if foundTab then exit repeat
	end repeat
	if not foundTab then
		make new document with properties {URL:targetURL}
	end if
end tell
delay 1
-- tell application "BetterTouchTool" to execute_assigned_actions_for_trigger "F3A75484-18DF-4B5C-8E26-9D98BF1FB3E1"
-- tell application "kitty" to activate
']]

	-- require("typst-preview").setup({
	-- 	-- open_cmd = open_cmd,
	-- })
	local remote = vim.env.SSH_CONNECTION ~= nil

	require("typst-preview").setup({
		port = remote and 23627 or 0,
		host = "127.0.0.1",
		open_cmd = remote and "true" or nil,
	})
end

vim.api.nvim_create_user_command("TypstPreview", function(opts)
	setup()
	vim.cmd({
		cmd = "TypstPreview",
		args = opts.fargs,
		bang = opts.bang,
	})
end, {
	nargs = "*",
	bang = true,
	desc = "Lazy-load typst-preview.nvim",
})

-- Run before the plugin stops its servers on VimLeavePre.
vim.api.nvim_create_autocmd("VimLeavePre", {
	callback = function()
		local servers = package.loaded["typst-preview.servers"]
		if vim.v.exitreason ~= "restart" or not servers then return end
		local previews = {}
		for _, s in ipairs(servers.get_all()) do
			table.insert(previews, { s.path, s.mode, s.link })
		end
		if #previews > 0 then
			local data = vim.fn.string(vim.json.encode(previews))
			vim.fn.writefile({ "call luaeval('require(\"plugins.typst\")(_A)', " .. data .. ")" }, vim.v.this_session, "a")
		end
	end,
})

return function(data)
	setup()
	local servers = require("typst-preview.servers")
	local opts = require("typst-preview.config").opts
	local utils = require("typst-preview.utils")
	local visit, port, pending = utils.visit, opts.port, {}
	-- Tinymist reports the URL asynchronously. Skip only the first visit per restored URL.
	utils.visit = function(link)
		if not pending[link] then return visit(link) end
		pending[link] = nil
		if not next(pending) then utils.visit = visit end
	end
	for _, preview in ipairs(vim.json.decode(data)) do
		local path, mode, link = unpack(preview)
		pending[link] = true
		opts.port = tonumber(link:match(":(%d+)$"))
		servers.init(path, mode, require("typst-preview.events").listen)
	end
	opts.port = port
end
