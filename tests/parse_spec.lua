-- run: nvim -l tests/parse_spec.lua
vim.opt.rtp:prepend(vim.fn.getcwd())
local parse = require("md-image-latex.parse")

local failed = 0
local function check(name, cond)
	if not cond then
		failed = failed + 1
		print("FAIL: " .. name)
	end
end

local function at(lines, lnum, col) return parse.find(lines, lnum, col) end

local t = at({ "see ![alt](img/a.png \"title\") here" }, 1, 10)
check("md image", t and t.kind == "image" and t.src == "img/a.png")
check("md image outside", at({ "see ![alt](img/a.png) here" }, 1, 1) == nil)

t = at({ "![[pic.jpg|300]]" }, 1, 4)
check("wikilink size", t and t.wiki and t.src == "pic.jpg" and t.width_px == 300)
check("wikilink note", at({ "[[some note]]" }, 1, 3) == nil)

t = at({ "![x](<my pic.png>)" }, 1, 5)
check("angle dest", t and t.src == "my pic.png")

t = at({ "![x](my%20pic.png)" }, 1, 5)
check("url decode", t and t.src == "my pic.png")

t = at({ "a $e^{i\\pi}+1=0$ b" }, 1, 5)
check("inline math", t and t.kind == "math" and not t.display and t.tex == "e^{i\\pi}+1=0")
check("price", at({ "costs $5 and $6 total" }, 1, 8) == nil)

t = at({ "x", "$$", "a = b", "$$", "y" }, 3, 1)
check("block math", t and t.display and t.tex == "a = b" and t.start_lnum == 2 and t.end_lnum == 4)

t = at({ "$$x^2$$" }, 1, 3)
check("one line block", t and t.display and t.tex == "x^2")

t = at({ "\\[ a+b \\]" }, 1, 3)
check("bracket math", t and t.display and t.tex == "a+b")
t = at({ "\\( a \\)" }, 1, 3)
check("paren math", t and not t.display and t.tex == "a")

check("code fence", at({ "```", "$a$", "```" }, 2, 1) == nil)
check("inline code", at({ "`$a$`" }, 1, 2) == nil)
check("frontmatter", at({ "---", "t: $a$", "---" }, 2, 5) == nil)

if failed > 0 then
	os.exit(1)
end
print("parse: all ok")
