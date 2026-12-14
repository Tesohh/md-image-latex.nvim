local parse = require("md-image-latex.parse")

local M = {}

---@class mdil.Config
local defaults = {
	-- normal mode key in markdown buffers, false to disable
	keymap = "K",
	-- max preview size in terminal cells
	max_width = 60,
	max_height = 20,
	-- size of one terminal cell in pixels (only used to estimate preview height)
	cell_px = { w = 9, h = 18 },
	-- ask the terminal for the real cell size on first use
	cell_px_auto = true,
	latex = {
		-- "auto" (local TeX, then typst) | "tex" | "typst" | "online"
		backend = "auto",
		dpi = 300,
		-- 1.0 makes the math font (12pt) as tall as one text line
		zoom = 1.5,
		-- optional: fun(tex, display, fg_hex, dpi) -> url of a PNG
		online_url = nil,
	},
	cache_dir = vim.fn.stdpath("cache") .. "/md-image-latex",
}

M.config = vim.deepcopy(defaults)

local DESC = "Preview image or LaTeX under cursor"
local seq = 0

local function notify(msg, level) vim.notify("md-image-latex: " .. msg, level or vim.log.levels.WARN) end

---@return boolean
local function terminal_ok()
	if not (vim.ui and vim.ui.img) then
		notify("vim.ui.img is missing, Neovim 0.13+ is needed", vim.log.levels.ERROR)
		return false
	end
	if M._term_ok == nil then
		local ok, supported = pcall(vim.ui.img._supported)
		M._term_ok = ok and supported or false
	end
	if not M._term_ok then
		notify("terminal does not support the kitty graphics protocol")
	end
	return M._term_ok
end

---Cell size in pixels from the TTY window size (TIOCGWINSZ)
---@return {w: integer, h: integer}?
local function ioctl_cell_size()
	local ok, ffi = pcall(require, "ffi")
	if not ok then
		return nil
	end
	local sys = vim.uv.os_uname().sysname
	local req = sys == "Linux" and 0x5413 or (sys == "Darwin" and 0x40087468 or nil)
	if not req then
		return nil
	end
	local res
	pcall(function()
		ffi.cdef([[
			typedef struct { unsigned short row, col, xpixel, ypixel; } mdil_winsize;
			int ioctl(int fd, unsigned long req, ...);
		]])
	end)
	pcall(function()
		local ws = ffi.new("mdil_winsize")
		-- try stdout, stdin, stderr
		for fd = 1, 3 do
			local f = fd == 1 and 1 or (fd == 2 and 0 or 2)
			if ffi.C.ioctl(f, req, ws) == 0 and ws.xpixel > 0 and ws.ypixel > 0 and ws.col > 0 and ws.row > 0 then
				res = { w = ws.xpixel / ws.col, h = ws.ypixel / ws.row }
				return
			end
		end
	end)
	return res
end

---Find the real cell size once: ioctl first, then CSI 16 t
local function query_cell_size()
	if M._cell_queried or M.config.cell_px_auto == false then
		return
	end
	M._cell_queried = true
	local px = ioctl_cell_size()
	if px then
		M.config.cell_px = px
		return
	end
	pcall(vim.tty.request, "\27[16t", { timeout = 500 }, function(resp)
		local h, w = resp:match("^\27%[6;(%d+);(%d+)t$")
		if h and tonumber(w) > 0 and tonumber(h) > 0 then
			M.config.cell_px = { w = tonumber(w), h = tonumber(h) }
			return true
		end
	end)
end

---Preview the target under the cursor
---@return boolean found true when a target was under the cursor
function M.preview()
	local buf = vim.api.nvim_get_current_buf()
	local win = vim.api.nvim_get_current_win()
	local cur = vim.api.nvim_win_get_cursor(win)
	local lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	local target = parse.find(lines, cur[1], cur[2])
	if not target then
		return false
	end
	if not terminal_ok() then
		return true
	end
	query_cell_size()

	local cfg = M.config
	seq = seq + 1
	local my_seq = seq
	local display = require("md-image-latex.display")

	local function show(png)
		if not png or my_seq ~= seq then
			return
		end
		-- drop stale results
		if vim.api.nvim_get_current_win() ~= win or not vim.deep_equal(vim.api.nvim_win_get_cursor(win), cur) then
			return
		end
		local is_math = target.kind == "math"
		display.show(png, {
			win = win,
			target = target,
			natural_scale = is_math and (cfg.cell_px.h * cfg.latex.zoom) / (cfg.latex.dpi / 6) or 1,
			cell_px = cfg.cell_px,
			max_width = cfg.max_width,
			max_height = cfg.max_height,
		})
	end

	display.clear()
	if target.kind == "math" then
		require("md-image-latex.latex").render(target.tex, target.display, cfg.cache_dir, cfg.latex, show)
	else
		require("md-image-latex.resolve").resolve(target, buf, cfg.cache_dir, function(path)
			if not path or my_seq ~= seq then
				return
			end
			require("md-image-latex.convert").to_png(path, cfg.cache_dir, show)
		end)
	end
	return true
end

function M.close()
	seq = seq + 1
	require("md-image-latex.display").clear()
end

---@param m table keymap dict
local function run_map(m)
	if m.callback then
		return m.callback()
	end
	local rhs = m.rhs or ""
	if m.expr == 1 then
		rhs = vim.api.nvim_eval(rhs)
	end
	local keys = vim.api.nvim_replace_termcodes(rhs, true, false, true)
	vim.api.nvim_feedkeys(keys, m.noremap == 1 and "n" or "m", false)
end

---Run what K did before this plugin: user maps, LSP hover, then keywordprg
---@param key string
---@param buf integer
local function fallback(key, buf)
	for _, m in ipairs(vim.api.nvim_get_keymap("n")) do
		if m.lhs == key then
			return run_map(m)
		end
	end
	if #vim.lsp.get_clients({ bufnr = buf, method = "textDocument/hover" }) > 0 then
		return vim.lsp.buf.hover()
	end
	vim.cmd("normal! " .. key)
end

---@param buf integer
function M.attach(buf)
	local key = M.config.keymap
	if not key or not vim.api.nvim_buf_is_valid(buf) then
		return
	end
	if vim.b[buf].md_image_latex_key == key then
		return
	end
	-- remove a map from an earlier setup() with another key
	local old = vim.b[buf].md_image_latex_key
	if old then
		pcall(vim.keymap.del, "n", old, { buffer = buf })
	end
	vim.b[buf].md_image_latex_key = key
	vim.keymap.set("n", key, function()
		if not M.preview() then
			fallback(key, buf)
		end
	end, { buffer = buf, desc = DESC })
end

---@param opts? table
function M.setup(opts)
	M.config = vim.tbl_deep_extend("force", vim.deepcopy(defaults), opts or {})
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].filetype == "markdown" then
			M.attach(buf)
		end
	end
end

return M
