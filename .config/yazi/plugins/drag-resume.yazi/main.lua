--- @sync entry
-- zmx restores mouse tracking on attach, but doesn't replay Kitty OSC 72.
local M = {}

local function register(reattached)
	if not reattached and (Dnd._dragging or Dnd._dropping) then return end
	local tty = io.open("/dev/tty", "w")
	if tty then
		tty:write(M.offer)
		tty:close()
	end
end

local refresh = ya.sync(function()
	-- A blocking opener may own the terminal during a reconnect.
	local stat = io.open("/proc/self/stat")
	if not stat then return end
	local group, foreground = stat:read("*l"):match("^%d+ %(.+%) %S+ %d+ (%d+) %d+ %S+ (%S+)")
	stat:close()
	if M.offer and group and group == foreground then register(true) end
end)

function M:setup()
	local session = os.getenv("ZMX_SESSION")
	if not Dnd or not session or not session:match("^kzw%-") then return end
	if M.offer then return register() end
	local machine = io.open("/etc/machine-id")
	if not machine then return end
	machine:close()
	local dir = os.getenv("ZMX_DIR") or (os.getenv("XDG_RUNTIME_DIR") or "") .. "/zmx"
	-- Match Yazi's Linux machine id so Kitty requests remote file contents.
	local pipe = io.popen("tr -d '\\n' </etc/machine-id | openssl dgst -sha256 -hmac tty-dnd-protocol-machine-id")
	if not pipe then return end
	local hash = (pipe:read("*l") or ""):match("(%x+)$")
	if not pipe:close() or not hash or #hash ~= 64 then return end
	-- Replay all three registrations from Yazi, in startup order. The
	-- destination has its own machine ID; omitting it yields local paths.
	local id = "1:" .. hash
	M.offer = "\27]72;t=o:x=1;" .. id .. "\27\\"
		.. "\27]72;t=a;text/uri-list\27\\"
		.. "\27]72;t=a:x=1;" .. id .. "\27\\"
	register()

	local click = Current.click
	function Current:click(event, up)
		if not up and event.is_left then register() end
		return click(self, event, up)
	end

	-- Each KZW attachment hard-links the session socket, changing its ctime
	-- even when the pane size and client count stay the same.
	ya.async(function(path)
		local url = Url(path)
		local function changed()
			local stat = fs.cha(url)
			return stat and stat.ctime and stat.ctime.unix
		end
		local last = changed()
		while last do
			ya.sleep(0.5)
			local stamp = changed()
			if stamp and stamp ~= last then
				ya.sleep(0.25)
				refresh()
			end
			last = stamp
		end
	end, dir .. "/" .. session)
end

function M:entry()
	self:setup()
end

return M
