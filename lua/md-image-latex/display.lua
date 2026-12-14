local M = {}

local GROUP = "MdImageLatexDisplay"

---@type { id: integer, buf: integer, pos: integer[], float_win: integer?, float_buf: integer? }?
local active

---Read pixel size from the PNG header
---@param path string
---@return integer? w, integer? h
function M.png_size(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local head = f:read(24)
	f:close()
	if not head or #head < 24 or head:sub(2, 4) ~= "PNG" then
		return nil
	end
	local function u32(i)
		local a, b, c, d = head:byte(i, i + 3)
		return ((a * 256 + b) * 256 + c) * 256 + d
	end
	return u32(17), u32(21)
end

function M.clear()
	if active then
		pcall(vim.ui.img.del, active.id)
		if active.float_win and vim.api.nvim_win_is_valid(active.float_win) then
			pcall(vim.api.nvim_win_close, active.float_win, true)
		end
		if active.float_buf and vim.api.nvim_buf_is_valid(active.float_buf) then
			pcall(vim.api.nvim_buf_delete, active.float_buf, { force = true })
		end
		active = nil
	end
	pcall(vim.api.nvim_del_augroup_by_name, GROUP)
end

---@return boolean
function M.is_active() return active ~= nil end

local function on_change(ev)
	if not active then
		return
	end
	if ev.event == "CursorMoved" or ev.event == "CursorMovedI" then
		local pos = vim.api.nvim_win_get_cursor(0)
		if ev.buf == active.buf and pos[1] == active.pos[1] and pos[2] == active.pos[2] then
			return
		end
	end
	M.clear()
end

---@class mdil.ShowOpts
---@field win integer
---@field target mdil.Target
---@field natural_scale number scale applied to pixel size
---@field cell_px {w: integer, h: integer}
---@field max_width integer
---@field max_height integer

---Show a PNG near a target
---@param png string
---@param o mdil.ShowOpts
---@return boolean
function M.show(png, o)
	M.clear()
	local px_w, px_h = M.png_size(png)
	if not px_w then
		vim.notify("md-image-latex: invalid PNG: " .. png, vim.log.levels.WARN)
		return false
	end

	local win, t = o.win, o.target
	local buf = vim.api.nvim_win_get_buf(win)
	local wininfo = vim.fn.getwininfo(win)[1]
	local win_top = wininfo.winrow
	local win_bottom = wininfo.winrow + wininfo.height - 1
	local win_right = wininfo.wincol + wininfo.width - 1

	-- natural size in cells
	local cw = px_w * o.natural_scale / o.cell_px.w
	local ch = px_h * o.natural_scale / o.cell_px.h
	if t.width_px then
		cw = t.width_px / o.cell_px.w
		ch = cw * (px_h / px_w) * (o.cell_px.w / o.cell_px.h)
	end

	local start_pos = vim.fn.screenpos(win, t.start_lnum, t.col)
	local end_line = vim.api.nvim_buf_get_lines(buf, t.end_lnum - 1, t.end_lnum, false)[1] or ""
	local end_pos = vim.fn.screenpos(win, t.end_lnum, math.max(#end_line, 1))
	if start_pos.row == 0 or end_pos.row == 0 then
		return false
	end

	-- the box has a 1 cell border on every side
	local col = math.max(start_pos.col, wininfo.wincol + wininfo.textoff + 1)
	local room_below = win_bottom - end_pos.row - 2
	local room_above = start_pos.row - win_top - 2
	local room_right = win_right - col + 1 - 1

	-- pick the side with room, then shrink to fit
	local use_below = room_below >= math.min(math.ceil(ch), o.max_height) or room_below >= room_above
	local room = use_below and room_below or room_above
	local scale = math.min(1, o.max_width / cw, o.max_height / ch, room_right / cw, math.max(room, 1) / ch)
	local width = math.max(1, math.floor(cw * scale + 0.5))
	local height = math.max(1, math.ceil(ch * scale))
	-- interior top row (1-indexed screen)
	local row = use_below and (end_pos.row + 2) or (start_pos.row - 1 - height)

	-- opaque box under the image, so no text shows through or is covered
	local fbuf = vim.api.nvim_create_buf(false, true)
	vim.bo[fbuf].bufhidden = "wipe"
	vim.api.nvim_buf_set_lines(fbuf, 0, -1, false, vim.fn["repeat"]({ "" }, height))
	local fwin = vim.api.nvim_open_win(fbuf, false, {
		relative = "editor",
		row = row - 2,
		col = col - 2,
		width = width,
		height = height,
		style = "minimal",
		border = "rounded",
		focusable = false,
		zindex = 60,
	})
	vim.wo[fwin].winhighlight = "NormalFloat:NormalFloat,FloatBorder:FloatBorder"

	-- width only: the terminal keeps the aspect ratio
	local ok, id = pcall(vim.ui.img.set, vim.fn.readblob(png), { row = row, col = col, width = width, zindex = 100 })
	if not ok then
		pcall(vim.api.nvim_win_close, fwin, true)
		vim.notify("md-image-latex: " .. tostring(id), vim.log.levels.ERROR)
		return false
	end
	active = { id = id, buf = buf, pos = vim.api.nvim_win_get_cursor(win), float_win = fwin, float_buf = fbuf }

	local group = vim.api.nvim_create_augroup(GROUP, { clear = true })
	vim.api.nvim_create_autocmd({
		"CursorMoved",
		"CursorMovedI",
		"InsertEnter",
		"BufLeave",
		"WinLeave",
		"WinScrolled",
		"VimResized",
		"ModeChanged",
	}, { group = group, callback = on_change })
	return true
end

return M
