-- File bookmarks: ; opens the menu. Loads at startup so it maps ; before
-- flash does. Flash leaves ; alone when a mapping exists.
return {
  { "otavioschwanck/arrow.nvim", opts = { show_icons = true, leader_key = ";" } },
}
