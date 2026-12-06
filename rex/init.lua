-- Rex key bindings migrated from tmux and Herdr.
-- Both use ctrl+space as the prefix, so it is the first key of each sequence.
--
-- This file is managed by Home Manager (programs.rex.config in nix/common.nix),
-- so ~/.config/rex/init.lua is a link into the repository. Edit it here, switch,
-- then run `rex config reload` to apply it to a running server. Every target
-- gets the file; only the headless target runs a server.

-- tmux (~/.tmux.conf)
rex.bind("ctrl+space>space", "pane.send_key", { key = "ctrl+space" })
rex.bind("ctrl+space>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+space>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+space>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+space>l", "pane.focus", { direction = "right" })

-- Herdr (~/.config/herdr/config.toml)
rex.bind("ctrl+space>s", "session.switch")
rex.bind("ctrl+space>shift+l", "session.previous")
rex.bind("ctrl+space>shift+'", "pane.split", { direction = "down" })
rex.bind("ctrl+space>shift+5", "pane.split", { direction = "right" })
