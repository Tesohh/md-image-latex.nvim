local M = {}

local MITEX = "@preview/mitex:0.2.6"

---@param msg string
local function warn(msg)
	vim.notify("md-image-latex: " .. msg, vim.log.levels.WARN)
end

local function exe(name) return vim.fn.executable(name) == 1 end

local function has_sty(name)
	if not exe("kpsewhich") then
		return false
	end
	return vim.trim(vim.fn.system({ "kpsewhich", name })) ~= ""
end

---@return "tex"|"typst"|nil
function M.detect()
	if exe("latex") and exe("dvipng") then
		return "tex"
	end
	if exe("pdflatex") and (exe("pdftoppm") or exe("mutool")) then
		return "tex"
	end
	if exe("typst") then
		return "typst"
	end
	return nil
end

---@param name string
---@param fallback string
---@return string hex without #
local function hl_color(name, attr, fallback)
	local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
	local v = hl[attr]
	if type(v) == "number" then
		return string.format("%06x", v)
	end
	return fallback
end

---@return string fg, string bg
local function colors()
	local dark = vim.o.background == "dark"
	return hl_color("Normal", "fg", dark and "ffffff" or "000000"), hl_color("Normal", "bg", dark and "000000" or "ffffff")
end

---@param hex string
---@return string
local function dvipng_rgb(hex)
	local r, g, b = hex:match("(%x%x)(%x%x)(%x%x)")
	return string.format("rgb %.3f %.3f %.3f", tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255)
end

---@param cmd string[]
---@param cwd string
---@param cb fun(res: vim.SystemCompleted)
local function run(cmd, cwd, cb)
	local ok, err = pcall(vim.system, cmd, { cwd = cwd, text = true }, vim.schedule_wrap(cb))
	if not ok then
		cb({ code = 127, stdout = "", stderr = tostring(err), signal = 0 })
	end
end

---@param log_path string
---@param fallback string
---@return string
local function first_tex_error(log_path, fallback)
	local f = io.open(log_path, "r")
	if f then
		for line in f:lines() do
			if line:sub(1, 1) == "!" then
				f:close()
				return line
			end
		end
		f:close()
	end
	return fallback
end

---@param tex string
---@param display boolean
---@param fg string
---@param bg string
---@param use_color boolean
---@return string
local function tex_document(tex, display, fg, bg, use_color)
	local pre = { "\\documentclass[12pt]{article}" }
	if has_sty("amsmath.sty") then
		table.insert(pre, "\\usepackage{amsmath}")
	end
	if has_sty("amssymb.sty") then
		table.insert(pre, "\\usepackage{amssymb}")
	end
	local tight = has_sty("preview.sty")
	if tight then
		table.insert(pre, "\\usepackage[active,tightpage]{preview}")
	end
	if use_color and has_sty("xcolor.sty") then
		table.insert(pre, "\\usepackage{xcolor}")
		table.insert(pre, string.format("\\pagecolor[HTML]{%s}\\color[HTML]{%s}", bg:upper(), fg:upper()))
	end
	table.insert(pre, "\\pagestyle{empty}")

	local body
	if display and tex:match("^\\begin%s*{") then
		body = tex -- environments like align need no wrapper
	elseif display then
		-- \displaystyle keeps the page tight, \[ \] would span the full text width
		body = "$\\displaystyle " .. tex .. "$"
	else
		body = "$" .. tex .. "$"
	end
	if tight then
		body = "\\begin{preview}\n" .. body .. "\n\\end{preview}"
	end
	return table.concat(pre, "\n") .. "\n\\begin{document}\n" .. body .. "\n\\end{document}\n"
end

---@param work string
---@param src string
---@param out string
---@param opts {display: boolean, dpi: integer}
---@param fg string
---@param bg string
---@param cb fun(ok: boolean, err: string?)
local function render_tex(work, src, out, opts, fg, bg, cb)
	local use_dvi = exe("latex") and exe("dvipng")
	local doc = tex_document(src, opts.display, fg, bg, not use_dvi)
	vim.fn.writefile(vim.split(doc, "\n"), work .. "/f.tex")

	local engine = use_dvi and "latex" or "pdflatex"
	run({ engine, "-interaction=nonstopmode", "-halt-on-error", "f.tex" }, work, function(res)
		local ext = use_dvi and "dvi" or "pdf"
		if res.code ~= 0 or not vim.uv.fs_stat(work .. "/f." .. ext) then
			return cb(false, first_tex_error(work .. "/f.log", "LaTeX failed"))
		end
		if use_dvi then
			run({
				"dvipng",
				"-D",
				tostring(opts.dpi),
				"-T",
				"tight",
				"-bg",
				"Transparent",
				"-fg",
				dvipng_rgb(fg),
				"-o",
				out,
				"f.dvi",
			}, work, function(r)
				cb(r.code == 0 and vim.uv.fs_stat(out) ~= nil, "dvipng failed")
			end)
		elseif exe("pdftoppm") then
			run({ "pdftoppm", "-png", "-r", tostring(opts.dpi), "-singlefile", "f.pdf", "page" }, work, function(r)
				if r.code ~= 0 then
					return cb(false, "pdftoppm failed")
				end
				vim.uv.fs_rename(work .. "/page.png", out)
				if exe("magick") then
					run({ "magick", out, "-trim", "+repage", out }, work, function() cb(true) end)
				else
					cb(true)
				end
			end)
		else
			run({ "mutool", "draw", "-r", tostring(opts.dpi), "-o", out, "f.pdf" }, work, function(r)
				cb(r.code == 0 and vim.uv.fs_stat(out) ~= nil, "mutool failed")
			end)
		end
	end)
end

---@param work string
---@param src string
---@param out string
---@param opts {display: boolean, dpi: integer}
---@param fg string
---@param cb fun(ok: boolean, err: string?)
local function render_typst(work, src, out, opts, fg, cb)
	local longest = 0
	for run_ in src:gmatch("`+") do
		longest = math.max(longest, #run_)
	end
	local fence = string.rep("`", math.max(3, longest + 1))
	local fn = opts.display and "mitex" or "mi"
	local doc = table.concat({
		string.format('#import "%s": *', MITEX),
		"#set page(width: auto, height: auto, margin: 6pt, fill: none)",
		string.format('#set text(size: 12pt, fill: rgb("#%s"))', fg),
		string.format("#%s(%s\n%s\n%s)", fn, fence, src, fence),
	}, "\n")
	vim.fn.writefile(vim.split(doc, "\n"), work .. "/f.typ")
	run({ "typst", "compile", "--format", "png", "--ppi", tostring(opts.dpi), "f.typ", out }, work, function(res)
		if res.code ~= 0 or not vim.uv.fs_stat(out) then
			local err = vim.split(res.stderr or "", "\n")[1] or ""
			if err:match("package") or err:match("download") then
				err = err .. " (first use needs network access to fetch mitex)"
			end
			return cb(false, "typst failed: " .. err)
		end
		cb(true)
	end)
end

local online_warned = false

---@param work string
---@param src string
---@param out string
---@param opts table
---@param fg string
---@param cb fun(ok: boolean, err: string?)
local function render_online(work, src, out, opts, fg, cb)
	if not exe("curl") then
		return cb(false, "curl not found")
	end
	if not online_warned then
		online_warned = true
		warn("online backend sends formulas to a web service")
	end
	local url
	if opts.online_url then
		url = opts.online_url(src, opts.display, fg, opts.dpi)
	else
		local color = (tonumber(fg:sub(1, 2), 16) + tonumber(fg:sub(3, 4), 16) + tonumber(fg:sub(5, 6), 16)) > 384
				and "white"
			or "black"
		local body = (opts.display and "\\displaystyle " or "") .. src
		url = string.format(
			"https://latex.codecogs.com/png.latex?\\dpi{%d}\\color{%s}%s",
			opts.dpi,
			color,
			vim.uri_encode(body, "rfc2396")
		)
	end
	run({ "curl", "-fsSL", "--max-time", "20", "-o", out, url }, work, function(res)
		cb(res.code == 0 and vim.uv.fs_stat(out) ~= nil, "online render failed")
	end)
end

---@class mdil.LatexOpts
---@field backend "auto"|"tex"|"typst"|"online"
---@field dpi integer
---@field online_url? fun(tex: string, display: boolean, fg: string, dpi: integer): string

---Render a formula to a cached PNG
---@param tex string
---@param display boolean
---@param cache_dir string
---@param opts mdil.LatexOpts
---@param cb fun(png: string?)
function M.render(tex, display, cache_dir, opts, cb)
	local backend = opts.backend
	if backend == "auto" then
		backend = M.detect()
		if not backend then
			warn("no LaTeX renderer found: install typst, or latex+dvipng (see :checkhealth md-image-latex)")
			return cb(nil)
		end
	end

	local fg, bg = colors()
	local key = vim.fn.sha256(table.concat({ backend, tostring(display), fg, bg, tostring(opts.dpi), tex }, "\0")):sub(1, 24)
	vim.fn.mkdir(cache_dir, "p")
	local out = string.format("%s/tex-%s.png", cache_dir, key)
	if vim.uv.fs_stat(out) then
		return cb(out)
	end

	local work = vim.fn.tempname()
	vim.fn.mkdir(work, "p")
	local function done(ok, err)
		vim.fn.delete(work, "rf")
		if not ok then
			warn(err or "render failed")
			return cb(nil)
		end
		cb(out)
	end
	local o = { display = display, dpi = opts.dpi, online_url = opts.online_url }
	if backend == "tex" then
		render_tex(work, tex, out, o, fg, bg, done)
	elseif backend == "typst" then
		render_typst(work, tex, out, o, fg, done)
	else
		render_online(work, tex, out, o, fg, done)
	end
end

return M
