local M = {}

local ROOT_MARKERS = { ".obsidian", ".moxide.toml", ".marksman.toml", ".git" }

---@param msg string
local function warn(msg)
	vim.notify("md-image-latex: " .. msg, vim.log.levels.WARN)
end

---@param cache_dir string
---@param url string
---@param cb fun(path: string?)
local function download(cache_dir, url, cb)
	vim.fn.mkdir(cache_dir, "p")
	local ext = url:gsub("[?#].*$", ""):match("%.(%w+)$") or "img"
	local out = string.format("%s/dl-%s.%s", cache_dir, vim.fn.sha256(url):sub(1, 24), ext)
	if vim.uv.fs_stat(out) then
		return cb(out)
	end
	if vim.fn.executable("curl") == 0 then
		warn("curl is needed to preview remote images")
		return cb(nil)
	end
	local tmp = out .. ".part"
	vim.system(
		{ "curl", "-fsSL", "--max-time", "20", "--max-filesize", "52428800", "-o", tmp, url },
		{},
		vim.schedule_wrap(function(res)
			if res.code ~= 0 then
				os.remove(tmp)
				warn("download failed: " .. url)
				return cb(nil)
			end
			os.rename(tmp, out)
			cb(out)
		end)
	)
end

---Search a vault for a file by name, skipping hidden dirs
---@param root string
---@param tail string
---@return string?
local function find_in_tree(root, tail)
	local iter = vim.fs.dir(root, {
		depth = 8,
		-- return false to skip a directory
		skip = function(dir)
			local base = vim.fs.basename(dir)
			return not (base:match("^%.") or base == "node_modules")
		end,
	})
	for name, type in iter do
		if type == "file" and vim.fs.basename(name) == tail then
			return vim.fs.joinpath(root, name)
		end
	end
end

---Turn an image reference into a local file path
---@param target mdil.Target
---@param buf integer
---@param cache_dir string
---@param cb fun(path: string?)
function M.resolve(target, buf, cache_dir, cb)
	local src = target.src
	if src:match("^https?://") then
		return download(cache_dir, src, cb)
	end
	src = src:gsub("^file://", "")
	src = vim.fn.expand(src)

	local bufname = vim.api.nvim_buf_get_name(buf)
	local bufdir = bufname ~= "" and vim.fs.dirname(bufname) or vim.uv.cwd()
	local root = vim.fs.root(bufname ~= "" and bufname or bufdir, ROOT_MARKERS) or bufdir

	local candidates = {}
	if vim.fn.fnamemodify(src, ":p") == src and src:sub(1, 1) == "/" then
		-- vault-style "/img.png" can mean root-relative as well
		table.insert(candidates, src)
		table.insert(candidates, vim.fs.joinpath(root, src))
	else
		table.insert(candidates, vim.fs.joinpath(bufdir, src))
		table.insert(candidates, vim.fs.joinpath(root, src))
		table.insert(candidates, vim.fs.joinpath(vim.uv.cwd(), src))
	end
	for _, c in ipairs(candidates) do
		c = vim.fs.normalize(c)
		if vim.uv.fs_stat(c) then
			return cb(c)
		end
	end

	if target.wiki then
		local found = find_in_tree(root, vim.fs.basename(src))
		if found then
			return cb(found)
		end
	end

	warn("image not found: " .. src)
	cb(nil)
end

return M
