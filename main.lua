local clip_state = { paths = {}, mode = "copy" }

local selected_or_hovered = ya.sync(function()
	local tab, paths = cx.active, {}
	local function push(u)
		local s = tostring(u and (u.path or u.url) or ""):gsub("^local://", ""):gsub("^file://", "")
		if s ~= "" then paths[#paths + 1] = s end
	end
	for _, u in pairs(tab.selected) do push(u) end
	if #paths == 0 and tab.current.hovered then push(tab.current.hovered) end
	return paths
end)

local read_cwd = ya.sync(function()
	local cwd = cx.active.current.cwd
	return cwd and tostring(cwd):gsub("^local://", "") or nil
end)

local set_internal_clip = ya.sync(function(_, paths, mode)
	clip_state.paths = paths or {}
	clip_state.mode = mode or "copy"
end)

local get_internal_clip = ya.sync(function()
	local copy = {}
	for i, p in ipairs(clip_state.paths) do copy[i] = p end
	return { paths = copy, mode = clip_state.mode }
end)

local function notify(title, content, level, timeout)
	ya.notify({ title = title or "syspaste", content = content, level = level or "info", timeout = timeout or 4 })
end

local function pct_encode_path(p)
	return (p:gsub("[^%w%-%._~/]", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function pct_decode(s)
	return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

local function command_out(args)
	local out = Command(args[1])
		:arg({ table.unpack(args, 2) })
		:stdout(Command.PIPED)
		:stderr(Command.NULL)
		:output()
	if out and out.status and out.status.success and out.stdout and out.stdout ~= "" then
		return out.stdout
	end
	return nil
end

local function path_exists(p)
	local st = Command("test"):arg({ "-e", p }):stdout(Command.NULL):stderr(Command.NULL):status()
	return st and st.success == true
end

local function path_nonempty(p)
	local st = Command("test"):arg({ "-s", p }):stdout(Command.NULL):stderr(Command.NULL):status()
	return st and st.success == true
end

local function unique_dest(dst)
	if not path_exists(dst) then return dst end
	local dir, base = dst:match("^(.*)/([^/]+)$")
	if not dir or not base then return dst end
	local stem, suffix = base:match("^(.*)(%.[^%.]+)$")
	if not stem or stem == "" then stem, suffix = base, "" end
	for i = 1, 999 do
		local cand = string.format("%s/%s (%d)%s", dir, stem, i, suffix)
		if not path_exists(cand) then return cand end
	end
	return dst
end

local function transfer(cmd_name, src, dst)
	local flags = cmd_name == "cp" and { "-a", "--" } or { "--" }
	local args = { cmd_name }
	for _, f in ipairs(flags) do args[#args + 1] = f end
	args[#args + 1] = src
	args[#args + 1] = dst
	local st = Command(args[1])
		:arg({ table.unpack(args, 2) })
		:stdout(Command.NULL)
		:stderr(Command.NULL)
		:status()
	return st and st.success == true
end

local function store_internal()
	local paths = selected_or_hovered()
	if #paths == 0 then
		return notify("syspaste", "没有选中或悬停的文件", "warn", 3)
	end
	set_internal_clip(paths, "copy")
	notify("syspaste 临时剪贴板", string.format("已暂存 %d 项（仅插件内使用，未动系统剪贴板）", #paths))
end

local function paste_internal(action)
	local st = get_internal_clip()
	local paths = st.paths or {}
	if #paths == 0 then
		return notify("syspaste", "插件临时剪贴板为空（先用 e c c 暂存）", "warn", 3)
	end
	local cwd = read_cwd()
	if not cwd then
		return notify("syspaste", "无法获取当前目录", "error", 3)
	end

	local remaining, ok_n, fail_n = {}, 0, 0
	for _, src in ipairs(paths) do
		local name = src:match("([^/]+)$")
		if name and name ~= "" then
			local dst = unique_dest(cwd .. "/" .. name)
			if transfer(action, src, dst) then
				ok_n = ok_n + 1
			else
				fail_n = fail_n + 1
				if action == "mv" then remaining[#remaining + 1] = src end
			end
		end
	end

	if action == "mv" then
		set_internal_clip(remaining, "copy")
	end
	ya.emit("refresh", {})
	notify("syspaste", string.format("%s 完成：成功 %d 项%s", action == "cp" and "复制(cp)" or "移动(mv)", ok_n,
		fail_n > 0 and ("，失败 " .. fail_n .. " 项") or ""), fail_n > 0 and "warn" or "info", 4)
end

local function write_system_uris(uris)
	local is_wayland = os.getenv("XDG_SESSION_TYPE") == "wayland"
	local cmd = is_wayland
		and Command("wl-copy"):arg({ "-t", "text/uri-list" })
		or Command("xclip"):arg({ "-selection", "clipboard", "-i", "-t", "text/uri-list" })
	local c = cmd:stdin(Command.PIPED):stdout(Command.NULL):stderr(Command.NULL):spawn()
	if not c then return false end
	c:write_all(table.concat(uris, "\n") .. "\n")
	c:flush()
	ya.drop(c:take_stdin())
	local out = c:wait_with_output()
	return out and out.status and out.status.success == true
end

local function sys_copy_files()
	local paths = selected_or_hovered()
	if #paths == 0 then
		return notify("syspaste", "没有选中或悬停的文件", "warn", 3)
	end
	local uris = {}
	for _, p in ipairs(paths) do
		uris[#uris + 1] = "file://" .. pct_encode_path(p)
	end
	if write_system_uris(uris) then
		notify("syspaste", string.format("已复制 %d 项到系统剪贴板（可在其他软件粘贴）", #paths))
	else
		notify("syspaste", "写入系统剪贴板失败（请检查 xclip）", "error", 4)
	end
end

local function sys_clipboard_targets()
	if os.getenv("XDG_SESSION_TYPE") == "wayland" then
		return nil
	end
	local out = command_out({ "xclip", "-selection", "clipboard", "-t", "TARGETS", "-o" }) or ""
	local set = {}
	for t in out:gmatch("[^\r\n]+") do
		local s = t:gsub("%s+", "")
		if s ~= "" then set[s] = true end
	end
	return set
end

local function read_system_text(mime)
	if os.getenv("XDG_SESSION_TYPE") == "wayland" then
		return command_out({ "wl-paste", "-t", mime })
	end
	return command_out({ "xclip", "-selection", "clipboard", "-t", mime, "-o" })
end

local function paste_system_files(raw)
	local sources = {}
	for raw_line in raw:gmatch("[^\r\n]+") do
		local line = raw_line:gsub("^%s+", ""):gsub("%s+$", "")
		if line:sub(1, 7) == "file://" then
			local p = pct_decode(line:sub(8))
			if p ~= "" then sources[#sources + 1] = p end
		end
	end
	if #sources == 0 then return nil end

	local cwd = read_cwd()
	if not cwd then return 0, #sources end
	local ok_n, fail_n = 0, 0
	for _, src in ipairs(sources) do
		local name = src:match("([^/]+)$")
		if name and name ~= "" then
			if transfer("cp", src, unique_dest(cwd .. "/" .. name)) then
				ok_n = ok_n + 1
			else
				fail_n = fail_n + 1
			end
		end
	end
	return ok_n, fail_n
end

local IMAGE_MIMES = {
	{ mime = "image/png", ext = ".png" },
	{ mime = "image/jpeg", ext = ".jpg" },
	{ mime = "image/webp", ext = ".webp" },
	{ mime = "image/bmp", ext = ".bmp" },
	{ mime = "image/gif", ext = ".gif" },
}

local function paste_system_image(mime, ext, targets)
	local cwd = read_cwd()
	if not cwd then return false end
	local dst = unique_dest(cwd .. "/paste-" .. os.date("%Y%m%d-%H%M%S") .. ext)
	local script
	if os.getenv("XDG_SESSION_TYPE") == "wayland" or not targets then
		script = 'wl-paste -t "$1" > "$2"'
	else
		script = 'xclip -selection clipboard -t "$1" -o > "$2"'
	end
	local st = Command("sh"):arg({ "-c", script, "sh", mime, dst }):stdout(Command.NULL):stderr(Command.NULL):status()
	if st and st.success and path_nonempty(dst) then
		ya.emit("refresh", {})
		notify("syspaste", "已把剪贴板图片保存为 " .. (dst:match("([^/]+)$") or dst), "info", 4)
		return true
	end
	os.remove(dst)
	return false
end

local function sys_paste()
	local targets = sys_clipboard_targets()
	local raw = read_system_text("text/uri-list")
	if not raw and targets and targets["x-special/gnome-copied-files"] then
		raw = read_system_text("x-special/gnome-copied-files")
	end
	if raw and raw:find("file://", 1, true) then
		local ok_n, fail_n = paste_system_files(raw)
		if ok_n and ok_n > 0 then
			ya.emit("refresh", {})
			return notify("syspaste", string.format("从系统剪贴板粘贴文件完成：%d 成功%s", ok_n,
				fail_n and fail_n > 0 and ("，失败 " .. fail_n) or ""), fail_n and fail_n > 0 and "warn" or "info", 4)
		end
	end

	for _, im in ipairs(IMAGE_MIMES) do
		if not targets or targets[im.mime] then
			if paste_system_image(im.mime, im.ext, targets) then
				return
			end
		end
	end

	notify("syspaste", "系统剪贴板里没有可粘贴的文件或图片", "warn", 3)
end

return {
	entry = function(_, job)
		local args = (job and job.args) or {}
		local action = args[1] or "store"
		if action == "store" then
			return store_internal()
		elseif action == "cp" then
			return paste_internal("cp")
		elseif action == "mv" then
			return paste_internal("mv")
		elseif action == "sys-copy" then
			return sys_copy_files()
		elseif action == "paste" then
			return sys_paste()
		else
			return notify("syspaste", "未知参数: " .. tostring(action), "error", 3)
		end
	end,
}
