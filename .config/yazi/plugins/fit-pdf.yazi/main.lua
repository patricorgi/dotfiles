local M = {}

-- Newer Yazi returns a Time userdata. Only numbers can cross ya.sync here.
local function seconds(t)
	return type(t) == "number" and t or t.unix
end

local queue_limit = 8
local render_timeout = 15
local render_size = "1600"
local queues = {
	local_pdf = { pending = {}, failures = {} },
	remote = { pending = {}, failures = {} },
}

-- Only the queue bookkeeping runs on Yazi's main thread. The async entry task
-- owns the converter, so canceling a hover job does not cancel the render.
local request = ya.sync(function(_, lane, cache, path, page)
	local queue = queues[lane]
	for i, failure in ipairs(queue.failures) do
		if failure.cache == cache then
			if seconds(ya.time()) < failure.until_time then
				return failure
			end
			table.remove(queue.failures, i)
			break
		end
	end
	if queue.active == cache then
		return
	end
	for _, item in ipairs(queue.pending) do
		if item.cache == cache then
			return
		end
	end
	if #queue.pending == queue_limit then
		table.remove(queue.pending, 1)
	end
	queue.pending[#queue.pending + 1] = { cache = cache, path = path, page = page }
	if not queue.running then
		queue.running = true
		ya.emit("app:plugin", { "fit-pdf", lane, mode = "async" })
	end
end)

local take = ya.sync(function(_, lane)
	local queue = queues[lane]
	local item = table.remove(queue.pending, 1)
	queue.active = item and item.cache
	queue.running = item ~= nil
	return item
end)

local record_failure = ya.sync(function(_, lane, cache, err, bound)
	local failures = queues[lane].failures
	if #failures == queue_limit then
		table.remove(failures, 1)
	end
	failures[#failures + 1] = { cache = cache, err = err, bound = bound, until_time = seconds(ya.time()) + 5 }
end)

local function convert(item, prefix)
	local child, err = Command("pdftoppm")
		:arg({
			"-f", tostring(item.page), "-l", tostring(item.page), "-singlefile",
			"-scale-to", render_size, "-jpeg", "-jpegopt", "quality=" .. rt.preview.image_quality,
			item.path, prefix,
		})
		:stderr(Command.PIPED)
		:spawn()
	if not child then
		return "Failed to start pdftoppm: " .. tostring(err)
	end

	local deadline = seconds(ya.time()) + render_timeout
	local message, bound, stderr_closed
	while seconds(ya.time()) < deadline do
		if stderr_closed then
			local status, wait_err = child:try_wait()
			if status then
				if status.success then
					return
				end
				return message or ("pdftoppm exited with code " .. tostring(status.code)), bound
			elseif wait_err then
				child:start_kill()
				return "Failed to wait for pdftoppm: " .. tostring(wait_err)
			end
			ya.sleep(0.05)
		else
			local line, event = child:read_line_with({ timeout = math.max(1, math.floor((deadline - seconds(ya.time())) * 1000)) })
			if event == 3 then
				break
			elseif line then
				message = line:sub(1, 512)
				bound = bound or tonumber(line:match("the last page %((%d+)%)"))
			else
				stderr_closed = true
			end
		end
	end
	child:start_kill()
	return "PDF render timed out after " .. render_timeout .. " seconds"
end

local function render(item, id)
	local cache = Url(item.cache)
	if fs.cha(cache) then
		return
	end
	local prefix = string.format("%s-%s-%s", item.cache, seconds(ya.time()), id)
	local temporary = Url(prefix .. ".jpg")
	local ok, err, bound = pcall(convert, item, prefix)
	if ok and not err then
		local renamed, rename_err = fs.rename(temporary, cache)
		if renamed then
			return
		end
		err = "Failed to cache PDF preview: " .. tostring(rename_err)
	end
	fs.remove("file", temporary)
	return tostring(err), bound
end

function M:entry(job)
	local lane = job.args[1]
	if not queues[lane] then
		return
	end
	while true do
		local item = take(lane)
		if not item then
			return
		end
		local ok, err, bound = pcall(render, item, job.id)
		if not ok or err then
			record_failure(lane, item.cache, tostring(err), bound)
		end
	end
end

local function preview(job, file, lane)
	local base = ya.file_cache({ file = file, skip = job.skip })
	if not base then
		return
	end
	local cache = tostring(base) .. "-pdf-" .. render_size
	local image_path = cache .. ".jpg"
	local image = Url(image_path)
	local waiting
	while not fs.cha(image) do
		local failure = request(lane, image_path, tostring(file.path), job.skip + 1)
		if failure then
			if failure.bound and failure.bound > 0 and job.skip > 0 then
				ya.emit("peek", { failure.bound - 1, only_if = job.file.url, upper_bound = true })
				return
			end
			ya.preview_widget(job, ui.Text(failure.err):area(job.area):wrap(ui.Wrap.YES))
			return
		end
		if not waiting then
			ya.preview_widget(job, ui.Text("Rendering PDF…"):area(job.area))
			waiting = true
		end
		ya.sleep(0.1)
	end
	local _, err = require("fit-image"):show(job, image, cache)
	ya.preview_widget(job, err)
end

local function version(cha)
	return string.format("%.9f:%d", seconds(cha.mtime or 0), cha.len)
end

function M:peek(job)
	if not job.args.remote then
		return preview(job, job.file, "local_pdf")
	end

	local file, attempted = job.file
	while true do
		local current = version(file.cha)
		if file.cha.len > 0 and current ~= attempted then
			preview(job, file, "remote")
			attempted = current
		end
		ya.sleep(2)
		local cha = fs.cha(job.file.url, true)
		if cha then
			file = File({ url = job.file.url, cha = cha })
		end
	end
end

function M:seek(job)
	require("pdf"):seek(job)
end

return M
