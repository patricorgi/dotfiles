-- Compose the drag image from a 2x JetBrains Mono strip. No subprocess,
-- font lookup or filesystem access during the mouse gesture.
local M = {}
local height, left, cell, right = 72, 80, 18, 24
local glyphs = "0123456789 files"
local stride = (left + #glyphs * cell + right) * 4

local function setup_local_drop()
	-- In 26.9.1 the mouse-up can clear Root._dragging before the terminal
	-- reports drag completion. Always release the outgoing drag guard.
	local drag = Root.drag
	function Root:drag(event)
		if event.type == "end" or event.type == "error" then
			return Dnd.drag(event)
		end
		return drag(self, event)
	end

	-- Show the destination even when entering over a preview or sidebar.
	-- Keep the real coordinates: only the highlighted boxes accept drops.
	local drop = Root.drop
	function Root:drop(event)
		if tostring(cx.layer) == "mgr" then
			for _, child in ipairs(self:reflow()) do
				if child.drop == Current.drop and child._area.w > 0 then
					return child:drop(event)
				end
			end
		end
		return drop(self, event)
	end
end

local function badge(atlas, count)
	local text = count .. (count == 1 and " file" or " files")
	local offsets = {}
	for i = 1, #text do
		offsets[i] = (left + (glyphs:find(text:sub(i, i), 1, true) - 1) * cell) * 4
	end
	local parts = {}
	for row = 0, height - 1 do
		local start = row * stride
		parts[#parts + 1] = atlas:sub(start + 1, start + left * 4)
		for _, offset in ipairs(offsets) do
			parts[#parts + 1] = atlas:sub(start + offset + 1, start + offset + cell * 4)
		end
		parts[#parts + 1] = atlas:sub(start + stride - right * 4 + 1, start + stride)
	end
	return { format = 32, opacity = 0, width = left + #text * cell + right, height = height, data = table.concat(parts) }
end

function M:setup()
	if not Dnd then return end
	local dnd = require("dnd")
	if type(dnd.offer_uri_list) == "function" and not dnd.drag_offer then
		setup_local_drop()
	end
	local config = os.getenv("YAZI_CONFIG_HOME") or ((os.getenv("XDG_CONFIG_HOME") or os.getenv("HOME") .. "/.config") .. "/yazi")
	local function read(name)
		local file = io.open(config .. "/plugins/drag-badge.yazi/" .. name, "rb")
		if not file then return end
		local data = file:read("*a")
		file:close()
		return data
	end
	local atlas = read("badge.rgba")
	if not atlas or #atlas ~= stride * height then return end
	local png = read("single.png")
	local single = png and { format = 100, opacity = 0, width = 212, height = height, data = png }

	local function present(list)
		if #list == 0 then return false end
		rt.tty:queue("AgreeDrag", { type = "either", mimes = { "text/uri-list" } })
		rt.tty:queue("PresentDrag", { idx = 0, data = table.concat(list, "\r\n") })
		rt.tty:queue("PresentDragIcon", #list == 1 and single or badge(atlas, #list))
		rt.tty:queue("StartDrag", {})
		rt.tty:flush()
		return true
	end

	-- Homebrew 26.9.1 uses the local URI-only API.
	if type(dnd.drag_offer) ~= "function" then
		if type(dnd.offer_uri_list) == "function" and type(dnd.selected_uri_list) == "function" then
			function dnd.offer_uri_list()
				return present(dnd.selected_uri_list())
			end
		end
		return
	end

	-- Retain newer Yazi's transfer, finish and drop handlers.
	function dnd:drag_offer()
		local selected = cx.tab.selected
		local list, drag = {}, {}
		for i, f in ipairs(#selected > 0 and selected or { cx.tab.current.hovered }) do
			local path = tostring(f.path)
			local name = not f.url.spec.is_local and f.name
			list[i] = "file://" .. ya.percent_encode(name and path .. "/" .. name or path)
			drag[i] = { url = f.url, lstat = f.lstat }
		end
		self._drag = drag
		return present(list)
	end
end

return M
