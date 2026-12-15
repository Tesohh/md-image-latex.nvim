# md-image-latex.nvim

Preview images and LaTeX in markdown buffers with `K`.
Uses `vim.ui.img` (Neovim 0.13+, kitty graphics protocol).

## Use

- `K` on `![alt](path)` or `![[image.png|300]]`: shows the image
- `K` on `$x$`, `\(x\)`, `$$x$$` or `\[x\]` (also across lines): shows the formula
- `K` on anything else: runs what `K` did before
  - your own global `K` map, then LSP hover (markdown-oxide), then `keywordprg`
- The preview shows in a bordered box below (or above) the target and closes when the cursor moves
- Commands: `:MdPreview`, `:MdPreviewClose`

The plugin does not touch any LSP setting.

## Install

```lua
vim.pack.add({ "https://github.com/Tesohh/md-image-latex.nvim" })
```

`setup()` is optional.

```lua
require("md-image-latex").setup({
  keymap = "K", -- false to disable, then map require("md-image-latex").preview()
  max_width = 60,
  max_height = 20,
  cell_px = { w = 9, h = 18 }, -- used until the terminal reports its real cell size
  cell_px_auto = true,
  latex = {
    backend = "auto", -- "auto" | "tex" | "typst" | "online"
    dpi = 300,
    zoom = 1.5, -- 1.0 = math font as tall as one text line
  },
})
```

## Requirements

- A terminal with the kitty graphics protocol (kitty, ghostty, wezterm)
- For LaTeX, one of these (first match wins in `auto`):
  - `latex` + `dvipng`, or `pdflatex` + `pdftoppm`
  - `typst` (no TeX install; downloads the `mitex` package once)
  - `backend = "online"` sends formulas to codecogs (opt in only)
- For images that are not PNG: ImageMagick (`magick`) or `rsvg-convert` for SVG
- For remote images: `curl`

Run `:checkhealth md-image-latex` to see what is found.

## Notes

- Only the packages `amsmath` and `amssymb` are used, and only if installed
- Rendered files are cached in `stdpath("cache")/md-image-latex`
- Wikilink names are searched from the vault root (`.obsidian`, `.moxide.toml`, `.git`)
- tmux is not supported

## Tests

```sh
nvim -l tests/parse_spec.lua
nvim -l tests/render_spec.lua auto
nvim --headless -u NONE -l tests/e2e_spec.lua
```
