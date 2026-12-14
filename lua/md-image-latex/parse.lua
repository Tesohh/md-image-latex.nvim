local M = {}

local IMAGE_EXT = {
	png = true,
	jpg = true,
	jpeg = true,
	gif = true,
	webp = true,
	svg = true,
	bmp = true,
	tif = true,
	tiff = true,
	avif = true,
	heic = true,
	ico = true,
}

---@param path string
---@return boolean
function M.is_image_path(path)
	local clean = path:gsub("[?#].*$", "")
	local ext = clean:match("%.(%w+)$")
	return ext ~= nil and IMAGE_EXT[ext:lower()] == true
end

---Blank out frontmatter and fenced code so they never match
---@param lines string[]
---@return string[]
local function mask(lines)
	local out = {}
	local fence ---@type string?
	local in_front = false
	for i, line in ipairs(lines) do
		local blank = string.rep(" ", #line)
		if i == 1 and line:match("^%-%-%-%s*$") then
			in_front = true
			out[i] = blank
		elseif in_front then
			if line:match("^%-%-%-%s*$") or line:match("^%.%.%.%s*$") then
				in_front = false
			end
			out[i] = blank
		elseif fence then
			if line:match("^%s*" .. fence .. "+%s*$") then
				fence = nil
			end
			out[i] = blank
		else
			local f = line:match("^%s*(```+)") or line:match("^%s*(~~~+)")
			if f then
				fence = f:sub(1, 1):rep(#f)
				out[i] = blank
			else
				out[i] = line
			end
		end
	end
	return out
end

---@class mdil.Math
---@field s integer
---@field e integer
---@field tex string
---@field display boolean

---Find code spans and math spans. Stops after the span that starts past `limit`
---@param text string
---@param limit integer
---@return {s:integer,e:integer}[] code
---@return mdil.Math[] math
local function scan(text, limit)
	local code, math_spans = {}, {}
	local i = 1
	local function para_break(a, b)
		return text:sub(a, b):find("\n%s*\n") ~= nil
	end
	while true do
		local p = text:find("[\\`$]", i)
		if not p or p > limit then
			break
		end
		local c = text:sub(p, p)
		if c == "\\" then
			local n = text:sub(p + 1, p + 1)
			local close = (n == "[" and "\\]") or (n == "(" and "\\)") or nil
			if close then
				local q, qe = text:find(close, p + 2, true)
				if q then
					table.insert(math_spans, {
						s = p,
						e = qe,
						tex = vim.trim(text:sub(p + 2, q - 1)),
						display = n == "[",
					})
					i = qe + 1
				else
					i = p + 2
				end
			else
				i = p + 2
			end
		elseif c == "`" then
			local _, run_e = text:find("^`+", p)
			local n = run_e - p + 1
			local q, qe = run_e + 1, nil
			while true do
				local a, b = text:find("`+", q)
				if not a then
					break
				end
				if b - a + 1 == n then
					qe = b
					break
				end
				q = b + 1
			end
			if qe and not para_break(p, qe) then
				table.insert(code, { s = p, e = qe })
				i = qe + 1
			else
				i = run_e + 1
			end
		elseif text:sub(p + 1, p + 1) == "$" then
			local q, qe = text:find("$$", p + 2, true)
			if q then
				table.insert(math_spans, {
					s = p,
					e = qe,
					tex = vim.trim(text:sub(p + 2, q - 1)),
					display = true,
				})
				i = qe + 1
			else
				i = p + 2
			end
		else
			-- inline: opener has no space after it, closer has no space before and no digit after
			local q = p + 1
			local found
			while true do
				q = text:find("[\\$]", q)
				if not q then
					break
				end
				if text:sub(q, q) == "\\" then
					q = q + 2
				else
					found = q
					break
				end
			end
			local inner = found and text:sub(p + 1, found - 1)
			if
				found
				and inner ~= ""
				and not inner:match("^%s")
				and not inner:match("%s$")
				and not text:sub(found + 1, found + 1):match("%d")
				and not para_break(p, found)
			then
				table.insert(math_spans, { s = p, e = found, tex = inner, display = false })
				i = found + 1
			else
				i = p + 1
			end
		end
	end
	return code, math_spans
end

---@param s string
---@return string
local function url_decode(s)
	return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

---Find an image link or wikilink under `col` (1-indexed byte)
---@param line string
---@param col integer
---@return table?
local function image_on_line(line, col)
	-- markdown links: ![alt](dest "title")
	local init = 1
	while true do
		local s, b, bang = line:find("(!?)%[[^%]]*%]%(", init)
		if not s then
			break
		end
		local dest, dest_e
		if line:sub(b + 1, b + 1) == "<" then
			local close = line:find(">", b + 2, true)
			if close then
				dest, dest_e = line:sub(b + 2, close - 1), close
			end
		else
			local depth, k = 0, b + 1
			while k <= #line do
				local ch = line:sub(k, k)
				if ch == "(" then
					depth = depth + 1
				elseif ch == ")" then
					if depth == 0 then
						break
					end
					depth = depth - 1
				elseif ch:match("%s") then
					break
				end
				k = k + 1
			end
			dest, dest_e = line:sub(b + 1, k - 1), k - 1
		end
		if dest and dest ~= "" then
			local e = line:find(")", dest_e + 1, true) or dest_e
			if col >= s and col <= e and (bang == "!" or M.is_image_path(dest)) then
				return { src = url_decode(dest), s = s, e = e }
			end
			init = e + 1
		else
			init = b + 1
		end
	end

	-- wikilinks: ![[name.png|300]]
	init = 1
	while true do
		local s, e, bang, inner = line:find("(!?)%[%[([^%]]-)%]%]", init)
		if not s then
			break
		end
		if col >= s and col <= e then
			local target, size = inner:match("^([^|]*)|?(.*)$")
			target = target:gsub("[#^].*$", "")
			target = vim.trim(target)
			if M.is_image_path(target) then
				return { src = target, wiki = true, width_px = tonumber(size:match("^(%d+)")), s = s, e = e }
			end
		end
		init = e + 1
	end
end

---@class mdil.Target
---@field kind "image"|"math"
---@field src? string
---@field wiki? boolean
---@field width_px? integer
---@field tex? string
---@field display? boolean
---@field start_lnum integer
---@field end_lnum integer
---@field col integer

---Find the previewable thing at a position
---@param lines string[] buffer lines
---@param lnum integer 1-indexed
---@param col integer 0-indexed byte column
---@return mdil.Target?
function M.find(lines, lnum, col)
	local masked = mask(lines)
	local line = masked[lnum]
	if not line then
		return nil
	end

	local starts, pos = {}, 1
	for i, l in ipairs(masked) do
		starts[i] = pos
		pos = pos + #l + 1
	end
	local cur = starts[lnum] + col
	local text = table.concat(masked, "\n")
	local code, math_spans = scan(text, cur)

	local function in_code(offset)
		for _, c in ipairs(code) do
			if offset >= c.s and offset <= c.e then
				return true
			end
		end
		return false
	end

	local function line_of(offset)
		local lo, hi = 1, #starts
		while lo < hi do
			local mid = math.ceil((lo + hi) / 2)
			if starts[mid] <= offset then
				lo = mid
			else
				hi = mid - 1
			end
		end
		return lo
	end

	local img = image_on_line(line, col + 1)
	if img and not in_code(starts[lnum] + img.s - 1) then
		return {
			kind = "image",
			src = img.src,
			wiki = img.wiki,
			width_px = img.width_px,
			start_lnum = lnum,
			end_lnum = lnum,
			col = img.s,
		}
	end

	for _, m in ipairs(math_spans) do
		if cur >= m.s and cur <= m.e and m.tex ~= "" then
			local sl, el = line_of(m.s), line_of(m.e)
			return {
				kind = "math",
				tex = m.tex,
				display = m.display,
				start_lnum = sl,
				end_lnum = el,
				col = m.s - starts[sl] + 1,
			}
		end
	end
	return nil
end

return M
