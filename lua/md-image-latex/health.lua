local M = {}

function M.check()
	local h = vim.health
	h.start("md-image-latex")

	if vim.fn.has("nvim-0.13") == 1 and vim.ui and vim.ui.img then
		h.ok("vim.ui.img is available")
	else
		h.error("vim.ui.img is missing", { "Use Neovim 0.13 or newer" })
	end

	local ok, supported, msg = pcall(vim.ui.img._supported)
	if ok and supported then
		h.ok("terminal supports the kitty graphics protocol" .. (msg and (" (" .. msg .. ")") or ""))
	else
		h.warn("terminal did not confirm kitty graphics support", {
			"Use kitty, ghostty, wezterm or another terminal with the protocol",
			"tmux needs 'allow-passthrough' and is not tested",
		})
	end

	h.start("md-image-latex: LaTeX")
	local backend = require("md-image-latex.latex").detect()
	if backend == "tex" then
		h.ok("local TeX found (latex+dvipng or pdflatex+pdftoppm)")
	elseif backend == "typst" then
		h.ok("typst found, mitex package downloads on first use (needs network once)")
	else
		h.error("no LaTeX renderer found", { "Install typst (easiest), or latex and dvipng" })
	end
	for _, name in ipairs({ "latex", "dvipng", "pdflatex", "pdftoppm", "typst" }) do
		if vim.fn.executable(name) == 1 then
			h.info(name .. ": found")
		else
			h.info(name .. ": not found")
		end
	end

	h.start("md-image-latex: images")
	if vim.fn.executable("magick") == 1 or vim.fn.executable("convert") == 1 then
		h.ok("ImageMagick found: jpg, gif, webp and more can be shown")
	else
		h.warn("ImageMagick not found: only PNG (and SVG with rsvg-convert) can be shown")
	end
	if vim.fn.executable("rsvg-convert") == 1 then
		h.ok("rsvg-convert found: SVG supported")
	else
		h.info("rsvg-convert not found: SVG needs ImageMagick")
	end
	if vim.fn.executable("curl") == 1 then
		h.ok("curl found: remote images supported")
	else
		h.warn("curl not found: remote images cannot be shown")
	end
end

return M
