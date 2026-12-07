# SPDX-License-Identifier: GPL-3.0-only
class_name ModPanel
extends SettingsPanel
## 「Mod包管理」面板: 已安装页 (启停/调序/卸载) + 本地 zip 导入; 入口在设定菜单。
## 交互框架复用 SettingsPanel (照 save_location_panel 的做法), 逻辑全在可无头测试的 static:
##   installed_rows 由测试直接调, 面板实例只做展示与调度。
## pack_errors (启动时 Content.errors 快照) 缺省从 gc.content.errors() 取; 打开时由设定面板调用。

## 「启/关」在设定面板的 value 栏内向右挪 36 原版像素 (约 3 个汉字宽), 给行名多留一点位置
const VALUE_SHIFT := 36.0


## 已安装行 (已启用的按 enabled 顺序在前, 其余按 id 排序)。
## 行: {"id", "name", "version", "dir", "builtin" (res:// 的包), "main" (主包链, 只读),
##       "enabled", "shadowed" (user:// 包与内置同名)}
static func installed_rows(content_root := "user://content", builtin_root := "res://content", enabled: Array = []) -> Array:
	var builtin: Dictionary = {}   # id -> manifest
	for id in _pack_ids(builtin_root):
		builtin[id] = _manifest_of(builtin_root.path_join(id))
	var chain := _main_chain(builtin_root, builtin)
	var user: Dictionary = {}   # id -> manifest (被内置同名遮蔽的也列, 行上标 shadowed)
	for id in _pack_ids(content_root):
		user[id] = _manifest_of(content_root.path_join(id))
	var by_id: Dictionary = {}
	for id in builtin.keys():
		by_id[id] = _row(id, builtin_root, builtin[id], true, builtin, chain, enabled)
	for id in user.keys():   # 同 id 时 user 行覆盖内置行 (行上标 shadowed, 见设计 §6)
		by_id[id] = _row(id, content_root, user[id], false, builtin, chain, enabled)
	var out: Array = []
	for id in enabled:   # 启用顺序在前 (顺序 = 加载顺序)
		if String(id) in by_id and not out.has(by_id[String(id)]):
			out.append(by_id[String(id)])
	var rest: Array = by_id.keys()
	rest.sort()
	for id in rest:
		if not out.has(by_id[id]):
			out.append(by_id[id])
	return out


static func _row(id: String, root: String, m: Dictionary, is_builtin: bool, builtin: Dictionary, chain: Dictionary, enabled: Array) -> Dictionary:
	return {
		"id": id,
		"name": String(m.get("name", id)) if String(m.get("name", "")) != "" else id,
		"version": String(m.get("version", "")),
		"dir": root.path_join(id),
		"builtin": is_builtin,
		"main": chain.has(id),
		"enabled": enabled.has(id),
		"shadowed": builtin.has(id) and not is_builtin,
	}


## 主包链: content.json 的 "main" 按 base 递归闭包 (没有 content.json 时 = 没有 base 的第一个包, 同 ContentDB.default_main)
static func _main_chain(builtin_root: String, builtin: Dictionary) -> Dictionary:
	var c = _read_json(builtin_root.path_join("content.json"))
	var main := String(c.get("main", "")) if c is Dictionary else ""
	if main == "" and not builtin.is_empty():
		var ids: Array = builtin.keys()
		ids.sort()
		for id in ids:
			if (builtin[id].get("base", []) as Array).is_empty():
				main = String(id)
				break
	var out := {}
	var stack: Array = [main] if main != "" else []
	while not stack.is_empty():
		var id := String(stack.pop_back())
		if id == "" or out.has(id) or not builtin.has(id):
			continue
		out[id] = true
		for b in builtin[id].get("base", []):
			stack.append(String(b))
	return out


## 本地 zip 导入: 安装到 content_root, 成功后默认启用 (已在启用表则保持原顺序)。
static func import_zip(zip_path: String, content_root := "user://content", settings_path := ModStore.SETTINGS) -> Dictionary:
	var r := ModInstaller.install(zip_path, content_root)
	if bool(r.get("ok", false)):
		var id := String(r["id"])
		if not ModStore.enabled_ids(settings_path).has(id):
			if not ModStore.toggle(id, settings_path):
				r["ok"] = false
				r["error"] = "disk"
				r["arg"] = ""
	return r


static func _pack_ids(root: String) -> Array:
	var out: Array = []
	var d := DirAccess.open(root)
	if d == null:
		return out
	for id in d.get_directories():
		if FileAccess.file_exists(root.path_join(String(id)).path_join("manifest.json")):
			out.append(String(id))
	out.sort()
	return out


static func _manifest_of(dir: String) -> Dictionary:
	var m = _read_json(dir.path_join("manifest.json"))
	return m if m is Dictionary else {}


static func _read_json(p: String) -> Variant:
	if not FileAccess.file_exists(p):
		return null
	return JSON.parse_string(FileAccess.get_file_as_string(p))


# ---------------------------------------------------------------- 面板实例 (交互)

var pack_errors: Array = []   # 启动时 Content.errors 的快照, 已装页「启动错误」行逐条显示; 打开时缺省从 gc.content.errors() 取
var settings_path := ModStore.SETTINGS   # 测试注入沙盒 (缺省真实设定文件)
var content_root := "user://content"     # 测试注入沙盒 (缺省真实玩家内容目录)
var _entries: Array = []   # 当前列表: {"kind": "errors"|"pack"|"import_local", "row": {...}}
var _installed: Array = []   # installed_rows 结果 (启停/调序后刷新)
var _msg := ""             # 说明栏首行: 上一次操作的结果 / 错误 / 进行中提示
var _busy := false         # 导入 / 询问中: 不响应按键
var _changed := false      # 有未生效的改动 (顶栏提示重启)
var _sel_row_id := ""      # 调序后让光标留在同一行


func _ready() -> void:
	super._ready()
	layer = 55   # 设定面板 (54) 之上


## 设定面板的通用版式建完后再把 value 栏右移; 以元素方框左缘为基准重新居中
## (不能直接改已居中文字的 position.x, 那会把它当成新的方框左缘再居中一次)
func _build(title_key: String, hint_key: String) -> void:
	super._build(title_key, hint_key)
	var vr := UiLayout.rect("settings.value", 0)
	for v in _values:
		v.position.x = vr.position.x + VALUE_SHIFT
		v.set_align("center_in", vr.size.x, 0)


func total() -> int:
	return _entries.size()


## 打开并等到关闭; 返回 true = 有改动 (重启生效)
func open() -> bool:
	if pack_errors.is_empty() and gc != null:
		pack_errors = gc.content.errors()
	_refresh_installed()
	_rebuild(false)
	_body = PadMapPanel.Body.new()
	_build("modpanel.title", "modpanel.hint")
	_update()
	router.push(self, true)
	await closed
	router.pop(self)
	queue_free()
	return _changed


func _refresh_installed() -> void:
	_installed = installed_rows(content_root, "res://content", ModStore.enabled_ids(settings_path))


func _rebuild(reset_sel := true) -> void:
	_entries = []
	if not pack_errors.is_empty():
		_entries.append({"kind": "errors"})
	for r in _installed:
		_entries.append({"kind": "pack", "row": r})
	_entries.append({"kind": "import_local"})
	_n = _entries.size()
	if reset_sel:
		_sel = 0
	_sel = clampi(_sel, 0, maxi(0, _n - 1))
	if _sel_row_id != "":   # 调序/启停后光标留在原来的条目上
		for i in _entries.size():
			var e: Dictionary = _entries[i]
			if e.get("kind") == "pack" and String(e["row"]["id"]) == _sel_row_id:
				_sel = i
				break
		_sel_row_id = ""


func _confirm_entry() -> void:
	_msg = ""
	if _sel >= _entries.size():
		return
	var e: Dictionary = _entries[_sel]
	match e["kind"]:
		"pack":
			var r: Dictionary = e["row"]
			if bool(r["main"]):
				return   # 主包链只读, 说明栏解释
			if bool(r["shadowed"]):
				return
			_sel_row_id = String(r["id"])
			if ModStore.toggle(String(r["id"]), settings_path):
				_changed = true
				_refresh_installed()
				_rebuild()
		"import_local":
			_pick_local_zip()
			return
	_update()


## 查看键: 已装页 = 卸载确认
func _info_entry() -> void:
	if _sel >= _entries.size():
		return
	var e: Dictionary = _entries[_sel]
	if e["kind"] == "pack":
		_uninstall(e["row"])


func _move(d: int) -> void:   # 已装页左右: 相邻交换加载顺序 (仅已启用的行)
	if _sel >= _entries.size():
		return
	var e: Dictionary = _entries[_sel]
	if e["kind"] != "pack":
		return
	var r: Dictionary = e["row"]
	if not bool(r["enabled"]):
		return
	var ids: Array = []
	for x in _installed:
		if bool(x["enabled"]):
			ids.append(x["id"])
	var i := ids.find(String(r["id"]))
	var j := i + d
	if i < 0 or j < 0 or j >= ids.size():
		return
	var t = ids[i]
	ids[i] = ids[j]
	ids[j] = t
	if ModStore.set_enabled(ids, settings_path):
		_changed = true
		_sel_row_id = String(r["id"])
		_refresh_installed()
		_rebuild()


func _uninstall(row: Dictionary) -> void:
	if bool(row["builtin"]):   # 文件在安装包里, 删不掉; 说明栏解释
		return
	var ok := await _ask(UiStrings.t("modpanel.confirm.uninstall") % String(row["name"]), false)
	if not ok:
		return
	if not ModInstaller.uninstall(String(row["id"]), content_root):   # 目录删不掉 (文件被占用): 不动启用表, 不报「已卸载」
		_msg = UiStrings.t("modpanel.err.disk")
		_update()
		return
	var ids: Array = ModStore.enabled_ids(settings_path)
	ids.erase(String(row["id"]))
	ModStore.set_enabled(ids, settings_path)
	_changed = true
	_msg = UiStrings.t("modpanel.uninstalled") % String(row["name"])
	_sel_row_id = ""
	_sel = 0
	_refresh_installed()
	_rebuild()
	_update()


## 询问框: ChoiceBox 以 overlay 入栈压在本面板之上 (ask 自己 push/pop), 答完协程恢复;
## _busy 期间面板不吃输入, 双保险
func _pick_local_zip() -> void:
	if _busy:
		return
	var path := await _choose_zip()
	if path == "":
		return
	_busy = true
	_msg = UiStrings.t("modpanel.importing")
	_update()
	var tmp := _copy_zip_to_user(path)
	if tmp == "":
		_busy = false
		_msg = UiStrings.t("modpanel.import.bad")
		_update()
		return
	var res := import_zip(tmp, content_root, settings_path)
	DirAccess.remove_absolute(tmp)
	if bool(res.get("ok", false)):
		_changed = true
		_msg = UiStrings.t("modpanel.done")
		_refresh_installed()
		_rebuild()
	else:
		_msg = _install_err(res)
	_busy = false
	_update()


func _choose_zip() -> String:
	if DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE):
		var picked: Array = []
		var done := [false]
		var start := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
		if start == "":
			start = "user://"
		var filters := PackedStringArray(["application/zip"])
		if OS.get_name() != "Android":
			filters = PackedStringArray(["*.zip ; ZIP"])
		var cb := func(ok: bool, paths: PackedStringArray, _idx: int) -> void:
			if ok:
				for p in paths:
					picked.append(String(p))
			done[0] = true
		DisplayServer.file_dialog_show(UiStrings.t("modpanel.import"), start, "", false,
			DisplayServer.FILE_DIALOG_MODE_OPEN_FILE, filters, cb)
		while not done[0]:
			await get_tree().process_frame
		return String(picked[0]) if not picked.is_empty() else ""
	var fd := FileDialog.new()
	fd.access = FileDialog.ACCESS_FILESYSTEM
	fd.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	fd.filters = PackedStringArray(["*.zip ; ZIP"])
	add_child(fd)
	fd.popup_centered_ratio(0.8)
	var picked := ""
	fd.file_selected.connect(func(p: String) -> void: picked = p)
	fd.canceled.connect(func() -> void: picked = "")
	while fd.visible:
		await get_tree().process_frame
	fd.queue_free()
	return picked


func _copy_zip_to_user(path: String) -> String:
	var src := FileAccess.open(path, FileAccess.READ)
	if src == null:
		return ""
	var dir := "user://import"
	DirAccess.make_dir_recursive_absolute(dir)
	var dst := dir.path_join("local_%d.zip" % Time.get_ticks_msec())
	var out := FileAccess.open(dst, FileAccess.WRITE)
	if out == null:
		return ""
	while src.get_position() < src.get_length():
		var buf := src.get_buffer(1 << 20)
		if buf.is_empty():
			break
		out.store_buffer(buf)
	src.close()
	out.close()
	return dst


func _ask(question: String, default_yes: bool) -> bool:
	_busy = true
	var cb := ChoiceBox.new()
	add_child(cb)
	var ok: bool = await cb.ask(question, "", "", default_yes, -1, 0, 0, true)
	_busy = false
	cb.queue_free()
	return ok


## 行名可用宽度 (原版像素): 到 启/关 文字的左缘再留 4px。
## settings.value 是居中排版, 不能只看它的方框起点 (方框左半边是空的, 文字在中间)。
static func row_label_width() -> float:
	var vr := UiLayout.rect("settings.value", 0)
	var rr := UiLayout.rect("settings.row", 0)
	var value_w := UiText.measure(UiStrings.t("modpanel.row.on"))
	return vr.position.x + VALUE_SHIFT + (vr.size.x - value_w) * 0.5 - rr.position.x - 4.0


## 长名字截断到行名栏宽度内 (原版像素, 按字节宽), 末尾加 "..."。
static func _fit_label(s: String, max_w: float) -> String:
	if UiText.measure(s) <= max_w:
		return s
	var out := ""
	for ch in s:
		if UiText.measure(out + ch + "...") > max_w:
			break
		out += ch
	return out + "..."


func _update() -> void:
	_scroll_to_sel()
	var sel_c := UiLayout.color("settings.sel_color", Color8(255, 224, 116))
	var dim_c := UiLayout.color("settings.dim_color", Color8(170, 160, 140))
	var row_w := row_label_width()
	for s in _vis:
		var e_idx: int = _top + s
		var on := e_idx < total()
		var kind := String(_entries[e_idx]["kind"]) if on else ""
		_rows[s].visible = on
		_values[s].visible = on
		_buttons[s].visible = false
		if not on:
			continue
		var row: Dictionary = _entries[e_idx].get("row", {})
		var c := sel_c if e_idx == _sel else dim_c
		_rows[s].color = c
		_values[s].color = c
		match kind:
			"errors":
				_rows[s].text = UiStrings.t("modpanel.boot_errors")
				_values[s].text = ""
			"pack":
				_rows[s].text = _fit_label(String(row["name"]), row_w)
				_values[s].text = UiStrings.t("modpanel.row.on" if bool(row["enabled"]) else "modpanel.row.off")
				if bool(row["main"]):
					c = c.darkened(0.45)
					_rows[s].color = c
					_values[s].color = c
			"import_local":
				_rows[s].text = UiStrings.t("modpanel.import")
				_values[s].text = ""
	var lines := []
	if _changed:
		lines.append(UiStrings.t("modpanel.needs_restart"))
	if _msg != "":
		lines.append(_msg)
	elif _sel < total():
		lines.append(_row_desc(_entries[_sel]))
	_desc.text = "\n".join(lines)
	_body.queue_redraw()


## 选中行的说明 (没有 _msg 时显示): 完整包名 + 版本 + 标签 (行名放不下时靠这里看全)
func _row_desc(e: Dictionary) -> String:
	match String(e["kind"]):
		"errors":
			var out: Array = []
			for x in pack_errors:
				out.append(String(x))
			return "\n".join(out)
		"pack":
			var r: Dictionary = e["row"]
			var tags: Array = []
			if bool(r["main"]):
				tags.append(UiStrings.t("modpanel.tag.main"))
			if bool(r["builtin"]):
				tags.append(UiStrings.t("modpanel.tag.builtin"))
			elif bool(r["shadowed"]):
				tags.append(UiStrings.t("modpanel.tag.shadowed"))
			else:
				tags.append(UiStrings.t("modpanel.tag.manual"))
			var head := String(r["name"])
			if String(r["version"]) != "":
				head += "  " + String(r["version"])
			return head + "\n" + " ".join(tags)
		"import_local":
			return UiStrings.t("modpanel.import.hint")
	return ""


## ModInstaller 的错误码 -> 玩家看的一句话 (engine 的提示原文直接显示)
static func _install_err(res: Dictionary) -> String:
	var code := String(res["error"])
	if code == "engine":
		return String(res["arg"])
	var t := UiStrings.t("modpanel.err." + code)
	return t % String(res["arg"]) if t.contains("%s") else t


func ui_hits() -> Array:
	var out: Array = []
	var rr := UiLayout.rect("settings.row", 0)
	var vr := UiLayout.rect("settings.value", 0)
	var pad := UiLayout.num("settings.hit", "pad", 4)
	for s in _vis:
		var e: int = _top + s
		if e >= total():
			break
		var y := UiLayout.at("settings.row", s).y - 1.0
		var x0 := rr.position.x - pad
		out.append(UiHit.area(Rect2(x0, y, vr.position.x + vr.size.x + 16.0 - x0, rr.size.y), e, _origin))
	return out


func ui_select(i) -> void:
	_sel = int(i)
	_msg = ""
	_update()


func ui_outside_action() -> int:
	return UiAction.CANCEL


func ui_action(a: UiAction) -> bool:
	if a.echo or _busy:
		return true
	match a.kind:
		UiAction.UP:
			_sel = posmod(_sel - 1, total())
			_msg = ""
		UiAction.DOWN:
			_sel = posmod(_sel + 1, total())
			_msg = ""
		UiAction.LEFT:
			_move(-1)
		UiAction.RIGHT:
			_move(1)
		UiAction.CONFIRM:
			_confirm_entry()
			return true
		UiAction.INFO:
			_info_entry()
			return true
		UiAction.CANCEL, UiAction.MENU:
			closed.emit(_changed)
			return true
		_:
			return true
	_update()
	return true
