local M = {}

local PNG_MAGIC = "\137PNG\r\n\26\n"

---@param path string
---@return boolean
function M.is_png(path)
	local f = io.open(path, "rb")
	if not f then
		return false
	end
	local head = f:read(8)
	f:close()
	return head == PNG_MAGIC
end

---@param msg string
local function warn(msg)
	vim.notify("md-image-latex: " .. msg, vim.log.levels.WARN)
end

---Commands that can make a PNG, in order of preference
---@param src string
---@param out string
---@return string[][]
local function commands(src, out)
	local cmds = {}
	local is_svg = src:lower():match("%.svg$") ~= nil
	if is_svg and vim.fn.executable("rsvg-convert") == 1 then
		table.insert(cmds, { "rsvg-convert", "-o", out, src })
	end
	-- [0] picks the first frame of gifs
	if vim.fn.executable("magick") == 1 then
		table.insert(cmds, { "magick", src .. "[0]", "PNG32:" .. out })
	elseif vim.fn.executable("convert") == 1 then
		table.insert(cmds, { "convert", src .. "[0]", "PNG32:" .. out })
	end
	return cmds
end

---Make sure a file is a PNG. Converts and caches when needed
---@param path string
---@param cache_dir string
---@param cb fun(png: string?)
function M.to_png(path, cache_dir, cb)
	if M.is_png(path) then
		return cb(path)
	end
	local stat = vim.uv.fs_stat(path)
	if not stat then
		return cb(nil)
	end
	vim.fn.mkdir(cache_dir, "p")
	local key = vim.fn.sha256(table.concat({ path, stat.mtime.sec, stat.size }, "\0")):sub(1, 24)
	local out = string.format("%s/img-%s.png", cache_dir, key)
	if vim.uv.fs_stat(out) then
		return cb(out)
	end

	local cmds = commands(path, out)
	if #cmds == 0 then
		warn("cannot show non-PNG image: install ImageMagick (magick) or rsvg-convert")
		return cb(nil)
	end

	local function try(i)
		local cmd = cmds[i]
		if not cmd then
			warn("cannot convert image to PNG: " .. path)
			return cb(nil)
		end
		vim.system(
			cmd,
			{},
			vim.schedule_wrap(function(res)
				if res.code == 0 and vim.uv.fs_stat(out) then
					cb(out)
				else
					try(i + 1)
				end
			end)
		)
	end
	try(1)
end

return M
