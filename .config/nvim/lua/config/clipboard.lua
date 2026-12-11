local function present(name)
	local value = vim.env[name]
	return value ~= nil and value ~= ''
end

local terminal_osc52 = present('ZMX_SESSION')
	or ((present('SSH_CONNECTION') or present('SSH_TTY')) and not present('TMUX'))

if terminal_osc52 then
	local osc52_copy = require('vim.ui.clipboard.osc52').copy('+')
	local cached = { vim.fn.getreg('0', 1, true), vim.fn.getregtype('0') }
	local function copy(lines, regtype)
		cached = { vim.deepcopy(lines), regtype }
		osc52_copy(lines)
	end
	local function paste()
		-- Avoid OSC 52 reads, which may be denied and stall normal p/P.
		-- Use terminal paste (Cmd+V) for text copied outside Neovim.
		return vim.deepcopy(cached)
	end
	return {
		name = 'Terminal OSC 52',
		copy = { ['+'] = copy, ['*'] = copy },
		paste = { ['+'] = paste, ['*'] = paste },
		cache_enabled = 0,
	}
end

if not present('TMUX') then
	return false -- Let Neovim select the local clipboard provider.
end

return {
	name = 'tmux',
	copy = {
		['+'] = { 'tmux', 'load-buffer', '-w', '-' },
		['*'] = { 'tmux', 'load-buffer', '-w', '-' },
	},
	paste = {
		['+'] = { 'tmux', 'save-buffer', '-' },
		['*'] = { 'tmux', 'save-buffer', '-' },
	},
	cache_enabled = 1,
}
