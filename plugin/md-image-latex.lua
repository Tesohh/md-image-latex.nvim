if vim.g.loaded_md_image_latex or vim.fn.has("nvim-0.13") == 0 then
	return
end
vim.g.loaded_md_image_latex = true

vim.api.nvim_create_autocmd("FileType", {
	group = vim.api.nvim_create_augroup("MdImageLatex", { clear = true }),
	pattern = { "markdown", "markdown.mdx" },
	callback = function(ev) require("md-image-latex").attach(ev.buf) end,
})

vim.api.nvim_create_user_command("MdPreview", function()
	if not require("md-image-latex").preview() then
		vim.notify("md-image-latex: nothing to preview under cursor", vim.log.levels.INFO)
	end
end, { desc = "Preview image or LaTeX under cursor" })

vim.api.nvim_create_user_command("MdPreviewClose", function() require("md-image-latex").close() end, {
	desc = "Close the preview",
})
