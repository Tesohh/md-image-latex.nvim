-- run: nvim -l tests/render_spec.lua [backend]
vim.opt.rtp:prepend(vim.fn.getcwd())
local latex = require("md-image-latex.latex")
local convert = require("md-image-latex.convert")
local display = require("md-image-latex.display")

local cache = vim.fn.tempname()
local failed = 0
local function check(name, cond)
	print((cond and "ok:   " or "FAIL: ") .. name)
	if not cond then
		failed = failed + 1
	end
end

local function wait(fn)
	local result, done = nil, false
	fn(function(v)
		result, done = v, true
	end)
	vim.wait(60000, function() return done end, 20)
	return result
end

local backend = arg[1] or "auto"
for _, display_mode in ipairs({ false, true }) do
	local png = wait(function(cb)
		latex.render("\\int_0^1 x^2\\,dx = \\frac13", display_mode, cache, { backend = backend, dpi = 300 }, cb)
	end)
	local w, h = 0, 0
	if png then
		w, h = display.png_size(png)
	end
	check(("latex %s display=%s"):format(backend, tostring(display_mode)), png and convert.is_png(png) and w > 10 and h > 10)
	if png then
		print(("      %dx%d px"):format(w, h))
	end
end

-- non-png conversion
local svg = vim.fn.tempname() .. ".svg"
vim.fn.writefile({ '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20"><rect width="40" height="20" fill="red"/></svg>' }, svg)
local out = wait(function(cb) convert.to_png(svg, cache, cb) end)
check("svg -> png", out and convert.is_png(out))

if failed > 0 then
	os.exit(1)
end
