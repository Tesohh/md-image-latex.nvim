-- run: nvim --headless -u NONE -l tests/e2e_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
vim.cmd("runtime plugin/md-image-latex.lua")
local mdil = require("md-image-latex")

local calls = {}
vim.ui.img._supported = function() return true end
vim.ui.img.set = function(data, opts)
	table.insert(calls, { bytes = #data, opts = opts })
	return 1
end
vim.ui.img.del = function() return true end

local dir = vim.fn.tempname()
vim.fn.mkdir(dir, "p")
local png = vim.fn.system({ "magick", "-size", "200x100", "xc:red", "PNG32:" .. dir .. "/a.png" })
vim.fn.writefile({ "intro", "![a](a.png)", "text $x^2$ here", "plain" }, dir .. "/n.md")
vim.cmd("edit " .. dir .. "/n.md")
vim.cmd("set ft=markdown")

local failed = 0
local function check(name, cond)
	print((cond and "ok:   " or "FAIL: ") .. name)
	if not cond then failed = failed + 1 end
end

local km = vim.fn.maparg("K", "n", false, true)
check("buffer K map set", km.buffer == 1)

vim.api.nvim_win_set_cursor(0, { 2, 3 })
check("preview image", mdil.preview() == true)
vim.wait(3000, function() return #calls > 0 end)
check("image placed", #calls == 1 and calls[1].opts.width and calls[1].opts.row == 4 and calls[1].opts.col >= 1)
print(vim.inspect(calls[1] and calls[1].opts))

vim.api.nvim_win_set_cursor(0, { 3, 7 })
check("preview math", mdil.preview() == true)
vim.wait(60000, function() return #calls > 1 end)
check("math placed", #calls == 2)
print(vim.inspect(calls[2] and calls[2].opts))

vim.api.nvim_win_set_cursor(0, { 4, 1 })
check("plain text not handled", mdil.preview() == false)
os.exit(failed > 0 and 1 or 0)
