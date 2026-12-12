local api = vim.api
local cursors = api.nvim_create_namespace("nvim.multicursor")
local highlights = api.nvim_create_namespace("multicursor-word-highlights")

local function word_parts(line, col)
	return vim.fn.matchstr(line:sub(1, col), [[\k*$]]), vim.fn.matchstr(line:sub(col + 1), [[^\k\+]])
end

-- Draw only occurrences occupied by a cursor, without changing the search register.
api.nvim_set_decoration_provider(highlights, {
	on_win = function(_, win, buf, top, bottom)
		local word = vim.b[buf].multicursor_word
		if not word or #api.nvim_buf_get_extmarks(buf, cursors, 0, -1, { limit = 1 }) == 0 then
			return
		end

		local function highlight(row, col)
			local line = api.nvim_buf_get_lines(buf, row, row + 1, false)[1]
			if not line then
				return
			end
			local prefix, suffix = word_parts(line, col)
			if suffix ~= "" and prefix .. suffix == word then
				api.nvim_buf_set_extmark(buf, highlights, row, col - #prefix, {
					end_col = col + #suffix,
					hl_group = "Search",
					priority = vim.hl.priorities.user,
					ephemeral = true,
				})
			end
		end

		for _, mark in ipairs(api.nvim_buf_get_extmarks(buf, cursors, { top, 0 }, { bottom, -1 }, {})) do
			highlight(mark[2], mark[3])
		end
		if win == api.nvim_get_current_win() then
			local cursor = api.nvim_win_get_cursor(win)
			highlight(cursor[1] - 1, cursor[2])
		end
	end,
})

vim.keymap.set("n", "<Esc>", "<cmd>nohlsearch<CR><cmd>call nvim_buf_clear_namespace(0, " .. cursors .. ", 0, -1)<CR>", {
	desc = "Clear search highlights and extra cursors",
})

vim.keymap.set("n", "<C-n>", function()
	local cursor = api.nvim_win_get_cursor(0)
	local prefix, suffix = word_parts(api.nvim_get_current_line(), cursor[2])
	if suffix == "" then
		return
	end

	-- Match the whole word, placing each cursor on the same character as the original.
	local pattern = ([[\C\V\<%s\zs%s\>]]):format(vim.fn.escape(prefix, [[\]]), vim.fn.escape(suffix, [[\]]))
	local match = vim.fn.searchpos(pattern, "n", 0, 0, function()
		local candidate = api.nvim_win_get_cursor(0)
		if candidate[1] == cursor[1] and candidate[2] == cursor[2] then
			return true
		end
		local pos = { candidate[1] - 1, candidate[2] }
		return #api.nvim_buf_get_extmarks(0, cursors, pos, pos, { limit = 1 }) > 0
	end)
	if match[1] > 0 then
		vim.b.multicursor_word = prefix .. suffix
		api.nvim_buf_set_extmark(0, cursors, match[1] - 1, match[2] - 1, {})
		vim.bo.follow = true
	end
end, { desc = "Add cursor at next occurrence of word" })
