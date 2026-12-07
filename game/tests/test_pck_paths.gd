# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/test_base.gd"
## 市场/导入 mod 的 packs/*.pck 路径黑名单与已启用包扫描 (docs/设计_mod市场.md §8)。

const PckPaths = preload("res://engine/content/pck_paths.gd")
const ResPacks = preload("res://engine/core/res_packs.gd")
const ModInstaller = preload("res://engine/content/mod_installer.gd")


func _src() -> String:
	var p := tmp_dir("pck/src.bin")
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("x")
	f.close()
	return p


func _pck(path: String, targets: Array) -> String:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var p := PCKPacker.new()
	check(p.pck_start(path) == OK, "pck_start")
	var src := _src()
	for t in targets:
		check(p.add_file(String(t), src) == OK, "add_file " + String(t))
	check(p.flush() == OK, "flush")
	return path


func test_safe_pck_passes():
	var p := _pck(tmp_dir("pck/safe.pck"), ["mod/test/Face/x.png", "mod/test/anim.json"])
	eq(PckPaths.check(p), "", "素材包路径通过")


func test_unsafe_pck_rejected():
	eq(PckPaths.check(_pck(tmp_dir("pck/engine.pck"), ["engine/evil.gd"])), "path", "引擎脚本拒绝")
	eq(PckPaths.check(_pck(tmp_dir("pck/content.pck"), ["content/stage0/units.json"])), "path", "内容路径拒绝")
	eq(PckPaths.check(_pck(tmp_dir("pck/cfg.pck"), ["mod/x/config.cfg"])), "path", "cfg 拒绝")
	eq(PckPaths.check(_pck(tmp_dir("pck/gd.pck"), ["mod/x/a.gdc"])), "path", "gdc 拒绝")


func test_bad_pck_format_rejected():
	var p := tmp_dir("pck/bad.pck")
	DirAccess.make_dir_recursive_absolute(p.get_base_dir())
	var f := FileAccess.open(p, FileAccess.WRITE)
	f.store_string("not a pck")
	f.close()
	eq(PckPaths.check(p), "format", "坏格式拒绝")


func test_installer_rejects_unsafe_pck_inside_zip():
	var root := tmp_dir("pck/inst")
	var bad := _pck(tmp_dir("pck/zipbad.pck"), ["engine/evil.gd"])
	var z := tmp_dir("pck/zipbad.zip")
	DirAccess.make_dir_recursive_absolute(z.get_base_dir())
	var zp := ZIPPacker.new()
	check(zp.open(z) == OK, "zip open")
	check(zp.start_file("manifest.json") == OK, "manifest entry")
	zp.write_file(JSON.stringify({"format": "tdj-content/1", "id": "pckmod", "name": "pckmod", "version": "1.0.0", "base": []}).to_utf8_buffer())
	zp.close_file()
	check(zp.start_file("packs/evil.pck") == OK, "pck entry")
	zp.write_file(FileAccess.get_file_as_bytes(bad))
	zp.close_file()
	zp.close()
	eq(ModInstaller.install(z, root)["error"], "pck", "zip 里的非法 pck 拒绝")
	check(not DirAccess.dir_exists_absolute(root.path_join("pckmod")), "没有落盘")


func test_installed_pack_files_only_enabled_and_sorted():
	var root := tmp_dir("pck/content")
	var sp := tmp_dir("pck/settings.json")
	var a := _pck(root.path_join("amod/packs/a.pck"), ["mod/a/Face/x.png"])
	var z := _pck(root.path_join("zmod/packs/z.pck"), ["mod/z/Face/x.png"])
	var off := _pck(root.path_join("offmod/packs/o.pck"), ["mod/o/Face/x.png"])
	_pck(root.path_join("zmod/packs/bad.pck"), ["engine/evil.gd"])
	var f := FileAccess.open(sp, FileAccess.WRITE)
	f.store_string(JSON.stringify({"mods": ["zmod", "amod"]}))
	f.close()
	var files := ResPacks.installed_pack_files(root, sp)
	eq(files.size(), 2, "只含启用且合法的包")
	eq(String(files[0]["name"]), "mod/amod__a", "按挂载名字典序 1")
	eq(String(files[1]["name"]), "mod/zmod__z", "按挂载名字典序 2")
	check(FileAccess.file_exists(a) and FileAccess.file_exists(z) and FileAccess.file_exists(off), "文件都在")
