# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/test_base.gd"
## Mod 安装与本地导入的测试: ModStore (启用列表)、PckPaths (pck 黑名单)、ModInstaller (zip 安装)、
## ModPanel 行数据 / 本地导入。
## 写文件一律沙盒 (tmp_dir); 只有 test_install_loads_into_user_content 写真实 user://content (id 登记在 run_tests.gd)。

## ChoiceBox 的视觉 (Misc/MSG_BOX 动画) 依赖原版素材: 两个真集成测试只在有素材的环境跑;
## 本机无素材时靠 test_choice_overlay_wired 的源码扫描兜底
const REQUIRES_TEST := {
	"test_ask_boxes_are_routed_above_panel": ["original"],
	"test_uninstall_failure_reported": ["original"],
}


## 沙盒里的一份 settings.json (目录顺手建好)
func _settings(rel: String, initial := {}) -> String:
	var p := tmp_dir(rel)
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	if not initial.is_empty():
		SaveFile.write_json(p, initial)
	return p


# ---------------------------------------------------------------- ModStore

func test_toggle_writes_and_preserves_other_keys():
	var p := _settings("modstore/settings.json", SaveFile.stamp({"music": 7}, "settings"))
	check(ModStore.toggle("mymod", p), "toggle 写入成功")
	eq(ModStore.enabled_ids(p), ["mymod"], "尾部追加")
	eq(SaveFile.read_json(p)["music"], 7, "不动别的键")
	check(ModStore.toggle("mymod", p), "再 toggle = 关")
	eq(ModStore.enabled_ids(p), [], "移除")
	check(ModStore.set_enabled(["a", "", 3, "b"], p), "set_enabled")
	eq(ModStore.enabled_ids(p), ["a", "b"], "非法元素被过滤")


func test_bad_elements_are_filtered():
	var p := _settings("modstore/bad.json", {"mods": ["ok", "", 5, null]})
	eq(ModStore.enabled_ids(p), ["ok"], "混入的坏元素被丢, 不崩溃")


# ---------------------------------------------------------------- ModInstaller

func _manifest(id: String, extra := {}) -> Dictionary:
	var d := {"format": "tdj-content/1", "id": id, "name": id, "version": "1.0.0", "base": [], "tables": {}}
	d.merge(extra, true)
	return d


func _zip(path: String, entries: Array) -> String:   # [[zip 内路径, 文本内容], ...]
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var z := ZIPPacker.new()
	var err := z.open(path)
	check(err == OK, "zip 能建 %s (%d)" % [path, err])
	for e in entries:
		check(z.start_file(e[0]) == OK, "start_file %s" % e[0])
		z.write_file(String(e[1]).to_utf8_buffer())
		z.close_file()
	z.close()
	return path


func test_builtin_ids_lists_repo_packs():
	check(ModInstaller.builtin_ids().has("remake"), "remake 在内置表")
	check(ModInstaller.builtin_ids().has("example_mod"), "example_mod 在内置表")


func test_install_good_pack():
	var root := tmp_dir("inst/root")
	var z := _zip(tmp_dir("inst/good.zip"), [
		["manifest.json", JSON.stringify(_manifest("goodmod"))],
		["data/units.json", JSON.stringify([{"id": 0, "name": "X"}])]])
	var r := ModInstaller.install(z, root)
	check(r["ok"], "安装成功")
	eq(r["id"], "goodmod", "返回 id")
	eq(r["version"], "1.0.0", "返回 version")
	check(FileAccess.file_exists(root.path_join("goodmod/data/units.json")), "文件解压到位")


func test_import_row_present():
	var p := ModPanel.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(p)
	p._refresh_installed()
	p._rebuild()
	var found := false
	for e in p._entries:
		if String(e.get("kind", "")) == "import_local":
			found = true
	check(found, "已安装页有本地导入入口")
	p.queue_free()


func test_local_import_installs_and_enables():
	var root := tmp_dir("local/content")
	var sp := _settings("local/settings.json")
	var z := _zip(tmp_dir("local/localmod.zip"), [
		["manifest.json", JSON.stringify(_manifest("localmod"))],
		["stages/00/units.json", "[]"],
		["assets/Sprite/x.png", "png"]])
	var r := ModPanel.import_zip(z, root, sp)
	check(r["ok"], "本地导入成功")
	eq(r["id"], "localmod", "返回 id")
	eq(ModStore.enabled_ids(sp), ["localmod"], "默认启用")
	check(FileAccess.file_exists(root.path_join("localmod/stages/00/units.json")), "关卡解压到位")
	check(FileAccess.file_exists(root.path_join("localmod/assets/Sprite/x.png")), "素材解压到位")


func test_install_rejects_bad_entries():
	var root := tmp_dir("inst/root2")
	eq(ModInstaller.install(_zip(tmp_dir("inst/slip.zip"), [
		["manifest.json", JSON.stringify(_manifest("slipmod"))], ["../evil.txt", "x"]]), root)["error"], "entry", "zip-slip 拒绝")
	check(not DirAccess.dir_exists_absolute(root.path_join("slipmod")), "没有落盘")
	eq(ModInstaller.install(_zip(tmp_dir("inst/abs.zip"), [
		["manifest.json", JSON.stringify(_manifest("absmod"))], ["/etc/x", "x"]]), root)["error"], "entry", "绝对路径拒绝")
	eq(ModInstaller.install(_zip(tmp_dir("inst/bs.zip"), [
		["manifest.json", JSON.stringify(_manifest("bsmod"))], ["a\\b.txt", "x"]]), root)["error"], "entry", "反斜杠拒绝")
	eq(ModInstaller.install(_zip(tmp_dir("inst/nomani.zip"), [["data/x.json", "[]"]]), root)["error"], "manifest", "缺 manifest")
	eq(ModInstaller.install(_zip(tmp_dir("inst/badfmt.zip"), [
		["manifest.json", JSON.stringify(_manifest("badfmt", {"format": "x"}))]]), root)["error"], "format", "坏 format")
	eq(ModInstaller.install(_zip(tmp_dir("inst/badid.zip"), [
		["manifest.json", JSON.stringify(_manifest("BadID"))]]), root)["error"], "id", "大写 id 拒绝")
	eq(ModInstaller.install(_zip(tmp_dir("inst/badver.zip"), [
		["manifest.json", JSON.stringify(_manifest("badver", {"version": "1.0.0b"}))]]), root)["error"], "version", "坏 version")
	eq(ModInstaller.install(_zip(tmp_dir("inst/future.zip"), [
		["manifest.json", JSON.stringify(_manifest("future", {"engine_min": "99.0.0"}))]]), root)["error"], "engine", "引擎过旧拒绝")
	eq(ModInstaller.install(_zip(tmp_dir("inst/builtin.zip"), [
		["manifest.json", JSON.stringify(_manifest("example_mod"))]]), root, ["example_mod", "remake"])["error"], "builtin", "内置包冲突拒绝")


func test_install_entry_limits():
	ModInstaller.max_entries = 50000   # 防上一次测试中途出错漏复位 (审查发现 8)
	ModInstaller.max_total_bytes = 2000000000
	ModInstaller.max_entry_bytes = 268435456
	var root := tmp_dir("inst/root7")
	ModInstaller.max_entries = 2
	eq(ModInstaller.install(_zip(tmp_dir("inst/lim.zip"), [
		["manifest.json", JSON.stringify(_manifest("limmod"))], ["data/a.txt", "a"], ["data/b.txt", "b"]]), root)["error"], "limit", "条目数超限")
	ModInstaller.max_entries = 50000
	ModInstaller.max_total_bytes = 8
	eq(ModInstaller.install(_zip(tmp_dir("inst/lim2.zip"), [
		["manifest.json", JSON.stringify(_manifest("lim2mod"))], ["data/a.txt", "123456789"]]), root)["error"], "limit", "解压总量超限")
	ModInstaller.max_total_bytes = 2000000000
	ModInstaller.max_entry_bytes = 8
	eq(ModInstaller.install(_zip(tmp_dir("inst/lim3.zip"), [
		["manifest.json", JSON.stringify(_manifest("lim3mod"))], ["data/a.txt", "123456789"]]), root)["error"], "limit", "单条目解压后超限")
	ModInstaller.max_entry_bytes = 268435456


## 审查发现 2: 第二步改名 (tmp→dst) 失败时旧版本必须原样放回, 不能停在 .old-<id>
func test_install_rollback_keeps_old_version():
	ModInstaller.fail_rename = Callable()
	var root := tmp_dir("inst/root8")
	ModInstaller.install(_zip(tmp_dir("inst/rb1.zip"), [
		["manifest.json", JSON.stringify(_manifest("rbmod", {"version": "1.0.0"}))], ["data/a.txt", "a"]]), root)
	var n := [0]
	ModInstaller.fail_rename = func(_from, to):
		n[0] += 1
		return n[0] == 2   # 只让第 2 次改名 (tmp→dst) 失败; 第 3 次 (回滚 old→dst) 放行
	var r := ModInstaller.install(_zip(tmp_dir("inst/rb2.zip"), [
		["manifest.json", JSON.stringify(_manifest("rbmod", {"version": "2.0.0"}))], ["data/b.txt", "b"]]), root)
	ModInstaller.fail_rename = Callable()
	eq(r["error"], "disk", "第二步改名失败报 disk")
	check(FileAccess.file_exists(root.path_join("rbmod/data/a.txt")), "旧版本原样放回 (回滚)")
	check(not FileAccess.file_exists(root.path_join("rbmod/data/b.txt")), "新版没有落盘")
	check(not DirAccess.dir_exists_absolute(root.path_join(".old-rbmod")), "不留 .old 残留")


## 审查发现 1: 面板弹的确认框必须压在面板之上 (修复前 ChoiceBox.ask 的非 overlay push 把它插到面板下面, 永远答不了)
func test_ask_boxes_are_routed_above_panel():
	var p := ModPanel.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(p)
	p.router = InputRouter
	p.settings_path = _settings("ask/settings.json")
	p.content_root = tmp_dir("ask/content")
	InputRouter.push(p, true)   # 模拟 open() 的模态入栈
	var asked: Array = [null]
	var t := func(): asked[0] = await p._ask("问题?", true)
	t.call()   # 挂起在 ChoiceBox 上
	var top = InputRouter.top()
	check(top != null and top is ChoiceBox, "确认框是输入栈顶 (不是面板)")
	if top is ChoiceBox:
		(top as ChoiceBox).ui_action(UiAction.of(UiAction.CONFIRM))   # 选「是」
	check(bool(asked[0]), "确认框能被答「是」, 面板协程恢复")
	eq(InputRouter.top(), p, "答完面板回到栈顶")
	InputRouter.pop(p)
	p.queue_free()


## 审查发现 7: 卸载失败 (目录删不掉) 时不能报「已卸载」、不能动启用表
func test_uninstall_failure_reported():
	var sp := _settings("un/settings.json")
	var root := tmp_dir("un/content")
	_pack_at(root, "del2mod")
	ModStore.set_enabled(["del2mod"], sp)
	var p := ModPanel.new()
	(Engine.get_main_loop() as SceneTree).root.add_child(p)
	p.router = InputRouter
	p.settings_path = sp
	p.content_root = root
	p._refresh_installed()
	p._rebuild()
	p._body = PadMapPanel.Body.new()
	p._build("modpanel.title", "modpanel.hint")
	remove_tree(root.path_join("del2mod"))   # 模拟目录被占用/外部删除: uninstall 会失败
	var row: Dictionary = p._installed[0]
	p._uninstall(row)   # 挂起在确认框上
	var cb: ChoiceBox = null
	for c in p.get_children():
		if c is ChoiceBox:
			cb = c
	check(cb != null, "弹了确认框")
	if cb != null:
		cb._sel = 0   # 卸载确认框默认「否」, 先选「是」
		cb._update()
		cb.ui_action(UiAction.of(UiAction.CONFIRM))
	# 自动测试 (gc.fast) 下 ChoiceBox 走 0.3s 定时器而不是即时信号
	await (Engine.get_main_loop() as SceneTree).create_timer(0.4).timeout
	eq(p._msg, UiStrings.t("modpanel.err.disk"), "失败提示是磁盘错误")
	check(ModStore.enabled_ids(sp).has("del2mod"), "启用表没动")
	check(not p._changed, "不算有效改动")
	p.queue_free()


## 审查发现 1 的布线兜底 (无原版素材也能跑): ChoiceBox.ask 必须把 overlay 透传给 InputRouter.push,
## 面板 _ask 必须以 overlay=true 调它 —— 两条任一缺失, 确认框就压在面板下面收不到输入
func test_choice_overlay_wired():
	var cb_src := FileAccess.get_file_as_string("res://engine/ui/choice_box.gd")
	check(cb_src.contains("InputRouter.push(self, overlay)"), "ChoiceBox.ask 透传 overlay 给 push")
	check(not cb_src.contains("InputRouter.push(self)\n"), "没有残留非 overlay 的 push")
	var panel_src := FileAccess.get_file_as_string("res://engine/ui/mod_panel.gd")
	check(panel_src.contains('await cb.ask(question, "", "", default_yes, -1, 0, 0, true)'), "面板 _ask 以 overlay 弹确认框")


func test_update_replaces_and_survives_failure():
	var root := tmp_dir("inst/root4")
	var r1 = ModInstaller.install(_zip(tmp_dir("inst/v1.zip"), [
		["manifest.json", JSON.stringify(_manifest("upmod", {"version": "1.0.0"}))], ["data/a.txt", "a"]]), root)
	check(r1["ok"], "v1 装好")
	var r2 = ModInstaller.install(_zip(tmp_dir("inst/v2.zip"), [
		["manifest.json", JSON.stringify(_manifest("upmod", {"version": "2.0.0"}))], ["data/b.txt", "b"]]), root)
	check(r2["ok"], "v2 覆盖安装")
	check(FileAccess.file_exists(root.path_join("upmod/data/b.txt")), "新版文件在")
	check(not FileAccess.file_exists(root.path_join("upmod/data/a.txt")), "旧版文件被替换掉")
	check(not DirAccess.dir_exists_absolute(root.path_join(".old-upmod")), "旧目录清干净")
	var bad := _zip(tmp_dir("inst/v3.zip"), [["manifest.json", "not json"]])
	eq(ModInstaller.install(bad, root)["error"], "manifest", "更新中途失败")
	check(FileAccess.file_exists(root.path_join("upmod/data/b.txt")), "旧版本完好")
	check(not FileAccess.file_exists(root.path_join("upmod/data/c.txt")), "失败版没有落盘")


func test_uninstall():
	var root := tmp_dir("inst/root6")
	ModInstaller.install(_zip(tmp_dir("inst/del.zip"), [["manifest.json", JSON.stringify(_manifest("delmod"))]]), root)
	check(ModInstaller.uninstall("delmod", root), "卸载成功")
	check(not DirAccess.dir_exists_absolute(root.path_join("delmod")), "目录删掉")


func test_install_loads_into_user_content():
	var z := _zip(tmp_dir("inst/load.zip"), [
		["manifest.json", JSON.stringify(_manifest("test_mkt_load", {
			"tables": {"units": {"file": "data/units.json", "key": "id"}}}))],
		["data/units.json", JSON.stringify([{"id": 0, "name": "测试单位", "move": 9}])]])
	var r := ModInstaller.install(z)   # 缺省 dst = user://content
	check(r["ok"], "装进 user://content")
	var c := ContentDB.new()
	check(c.load_packs(["test_mkt_load"]), "内容层能加载")
	eq(c.record("units", 0)["name"], "测试单位", "数据生效")
	eq(int(c.record("units", 0)["move"]), 9, "字段读取")
	c.free()   # ContentDB 是 Node, 不 free 会成孤儿


# ---------------------------------------------------------------- ModPanel 行数据

func _pack_at(dir: String, id: String, extra := {}) -> String:
	DirAccess.make_dir_recursive_absolute(dir.path_join(id))
	var m := _manifest(id)
	m.merge(extra, true)
	var f := FileAccess.open(dir.path_join(id).path_join("manifest.json"), FileAccess.WRITE)
	f.store_string(JSON.stringify(m))
	f.close()
	return dir.path_join(id)


func test_installed_rows_marks():
	var root := tmp_dir("rows/content")
	_pack_at(root, "goodmod")
	_pack_at(root, "plainmod")
	var rows := ModPanel.installed_rows(root, "user://no_such", ["goodmod"])
	eq(rows[0]["id"], "goodmod", "启用的排第一")
	check(rows[0]["enabled"], "启用的行")
	eq(rows[0]["name"], "goodmod", "显示名取 manifest")
	var plain: Dictionary = {}
	for r in rows:
		if r["id"] == "plainmod":
			plain = r
	check(not plain.is_empty() and not plain["enabled"], "未启用的行")


func test_installed_rows_hides_builtin_packs():
	var b := tmp_dir("rows/builtin")
	DirAccess.make_dir_recursive_absolute(b)
	var cf := FileAccess.open(b.path_join("content.json"), FileAccess.WRITE)
	cf.store_string(JSON.stringify({"main": "fake_remake"}))
	cf.close()
	_pack_at(b, "fake_remake", {"base": ["fake_tdj"]})
	_pack_at(b, "fake_tdj")
	_pack_at(b, "extra")
	eq(ModPanel.installed_rows("user://no_such", b, ["extra"]).size(), 0, "内置包不列进面板")
	var user := tmp_dir("rows/user")
	_pack_at(user, "goodmod")
	_pack_at(user, "extra")   # 与内置同名: 被遮蔽
	var rows := ModPanel.installed_rows(user, b, ["goodmod"])
	eq(rows.size(), 2, "只列 user://content 里的包")
	eq(rows[0]["id"], "goodmod", "启用的排第一")
	check(bool(rows[0]["enabled"]) and not bool(rows[0]["shadowed"]), "普通玩家包可启停")
	var by_id := {}
	for r in rows:
		by_id[r["id"]] = r
	check(bool(by_id["extra"]["shadowed"]), "user 包被内置同名遮蔽")


func test_move_keeps_hidden_builtin_ids():
	var user := tmp_dir("rows/move")
	_pack_at(user, "aaa")
	_pack_at(user, "bbb")
	var sp := _settings("rows/move_settings.json", SaveFile.stamp({"mods": ["hidden_builtin", "aaa", "bbb"]}, "settings"))
	var mp := ModPanel.new()
	mp.settings_path = sp
	mp.content_root = user
	mp._refresh_installed()
	mp._rebuild()
	mp._sel = 0   # aaa
	mp._move(1)
	eq(ModStore.enabled_ids(sp), ["hidden_builtin", "bbb", "aaa"], "调序不丢没列出的内置 id")
	mp.free()


## 设定主菜单「Mod包管理」→ 打开 ModPanel → 取消回到设定
func test_settings_mods_entry_opens_panel():
	var Router = load("res://engine/input/input_router.gd")
	var tree := Engine.get_main_loop() as SceneTree
	var router = Router.new()
	var sp := SettingsPanel.new()
	sp.router = router
	tree.root.add_child(sp)
	sp.open()
	var idx: int = sp._srows().map(func(r): return r["key"]).find("mods")
	check(idx >= 0, "设定主菜单有「Mod包管理」")
	sp._sel = idx
	sp.ui_action(UiAction.new(UiAction.CONFIRM, "key"))
	var mp: ModPanel = null
	for c in tree.root.get_children():
		if c is ModPanel:
			mp = c
	check(mp != null, "Mod包管理面板作为子面板打开")
	if mp != null:
		check(not sp.visible, "设定菜单先藏起来")
		check(mp.total() > 0, "已安装列表有行")
		mp.ui_action(UiAction.new(UiAction.CANCEL, "key"))
		await tree.process_frame
		await tree.process_frame
		check(sp.visible, "关掉 Mod包管理 回到设定")
	sp.closed.emit(true)
	await tree.process_frame
	await tree.process_frame
	router.free()


func test_long_mod_name_is_truncated_to_row_width():
	var max_w := ModPanel.row_label_width()
	check(max_w >= 180.0, "启/关 右移后行名至少有 15 个汉字宽 (%dpx)" % int(max_w))
	var stage0_name := "第0幕应灵华 + 第1幕强化"
	eq(ModPanel._fit_label(stage0_name, max_w), stage0_name, "第0幕的名字完整显示, 不压到启/关")
	var long_name := "这是一个非常非常长的内容包名字, 用来验证截断会不会压到启关文字"
	var fitted := ModPanel._fit_label(long_name, max_w)
	check(UiText.measure(fitted) <= max_w, "超长名字截断到行名栏内")
	check(fitted.ends_with("..."), "截断带省略号")
	eq(ModPanel._fit_label("短名", max_w), "短名", "短名字原样显示")


func test_modpanel_strings_complete():
	var d: Dictionary = ContentDB._read_json_file("res://content/remake/text/ui.json")
	for k in ["modpanel.title", "modpanel.hint", "modpanel.import", "modpanel.import.hint", "modpanel.import.bad",
			"modpanel.importing", "modpanel.done", "modpanel.needs_restart", "modpanel.confirm.uninstall",
			"modpanel.row.on", "modpanel.row.off", "modpanel.tag.manual", "modpanel.tag.shadowed",
			"modpanel.err.open", "modpanel.err.entry", "modpanel.err.limit",
			"modpanel.err.manifest", "modpanel.err.format", "modpanel.err.id", "modpanel.err.version",
			"modpanel.err.builtin", "modpanel.err.disk", "modpanel.err.pck",
			"settings.mods.label", "settings.mods.value", "settings.mods.desc"]:
		check(d.has(k), "简体有键 %s" % k)
	eq(d.get("settings.mods.label"), "Mod包管理", "设定项名称")
	eq(d.get("modpanel.title"), "Mod包管理", "面板标题")
	check(not d.has("title.menu.item.4"), "标题菜单第 5 项已移除")
	var h: Dictionary = ContentDB._read_json_file("res://content/remake/locale/hant/text/ui.json")
	eq(h.get("modpanel.title"), "Mod包管理", "繁体面板标题")
	eq(h.get("settings.mods.label"), "Mod包管理", "繁体设定项名称")
