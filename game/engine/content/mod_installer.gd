# SPDX-License-Identifier: GPL-3.0-only
class_name ModInstaller
extends RefCounted
## mod zip 的校验与安装。全静态、纯文件操作, 不碰网络与 autoload。
## 一个 zip = 一个内容包目录 (根下 manifest.json); 安装 = 校验 → 解压到临时目录 → 原子替换 <dst_root>/<id>/。
## 错误码 (面板经 UiStrings 映射文案, ASCII):
##   "open" 打不开 zip | "entry" 非法路径条目 (arg=条目)
##   "limit" 条目数/解压总量超限 | "manifest" 缺/坏 manifest | "format" 非 tdj-content/1 | "id" 包名非法
##   "version" 版本非点分数字 | "engine" 引擎版本不符 (arg=ContentCompat 提示) | "builtin" 与内置包同名 | "disk" 写入失败
## zip 内 packs/ (素材 .pck) 解压后由 ResPacks 扫描挂载; 安装时检查包内路径黑名单。

const TMP_NAME := ".install-tmp"   # 临时解压目录 (点开头: 不可能是包 id; 崩溃残留会被面板当普通目录列出, 第二期再隐藏)
static var max_entries := 50000        # 测试可调低
static var max_total_bytes := 2000000000   # 解压总量上限 2 GB (防压缩炸弹), 测试可调低
static var max_entry_bytes := 268435456   # 单条目解压后上限 256 MB (read_file 之后、写盘之前拦), 测试可调低
static var fail_rename: Callable   # 测试注入: (from, to) -> bool, true = 模拟这步改名失败 (覆盖安装的回滚路径)

const ContentCompat = preload("res://engine/content/content_compat.gd")
const PckPaths = preload("res://engine/content/pck_paths.gd")


## 内置包 id (res://content 与 res://content/templates 下有 manifest 的目录): 同名 id 装了也会被内置包遮蔽
static func builtin_ids() -> Array:
	var out: Array = []
	for d in ["res://content", "res://content/templates"]:
		var da := DirAccess.open(d)
		if da == null:
			continue
		for id in da.get_directories():
			if FileAccess.file_exists(String(d).path_join(String(id)).path_join("manifest.json")):
				out.append(String(id))
	return out


## 安装本地 zip; builtin 是用来拒绝与内置包同名 id 的名单 (测试可注入)
static func install(zip_path: String, dst_root := "user://content", builtin := builtin_ids()) -> Dictionary:
	var tmp := dst_root.path_join(TMP_NAME)
	var z := ZIPReader.new()
	if z.open(zip_path) != OK:
		return _fail("open", tmp)
	var files := z.get_files()
	if files.size() > max_entries:
		z.close()
		return _fail("limit", tmp)
	for f in files:
		if not _entry_ok(String(f)):
			z.close()
			return _fail("entry", tmp, String(f))
	if not files.has("manifest.json"):
		z.close()
		return _fail("manifest", tmp)
	var m = JSON.parse_string(z.read_file("manifest.json").get_string_from_utf8())
	if not m is Dictionary:
		z.close()
		return _fail("manifest", tmp)
	var d: Dictionary = m
	var id := String(d.get("id", ""))
	var version := String(d.get("version", ""))
	if String(d.get("format", "")) != "tdj-content/1":
		z.close()
		return _fail("format", tmp)
	if not _id_ok(id):
		z.close()
		return _fail("id", tmp)
	if not ContentCompat.is_version(version):
		z.close()
		return _fail("version", tmp)
	var engine_err := ContentCompat.engine_error(d)
	if engine_err != "":
		z.close()
		return _fail("engine", tmp, id, version, engine_err)
	if builtin.has(id):
		z.close()
		return _fail("builtin", tmp, id, version)
	# 解压到临时目录, 全部成功才原子替换
	_remove_tree(tmp)
	if DirAccess.make_dir_recursive_absolute(tmp) != OK:
		z.close()
		return _fail("disk", tmp, id, version)
	var err := _extract(z, files, tmp)
	z.close()
	if err != "":
		return _fail(err, tmp, id, version)
	for f in files:
		var n := String(f)
		if n.begins_with("packs/") and n.to_lower().ends_with(".pck"):
			var pe := PckPaths.check(tmp.path_join(n))
			if pe != "":
				return _fail("pck", tmp, n, id, version)
	var dst := dst_root.path_join(id)
	var old := dst_root.path_join(".old-" + id)
	_remove_tree(old)
	var had_old := DirAccess.dir_exists_absolute(dst)
	if had_old and not _rename(dst, old):
		return _fail("disk", tmp, id, version)
	if not _rename(tmp, dst):
		if had_old:
			_rename(old, dst)   # 回滚: 旧版本原样放回, 不留在 .old-<id> (否则下次安装第一步就把唯一的旧版删了)
		_remove_tree(tmp)
		return _fail("disk", "", id, version)
	_remove_tree(old)
	return {"ok": true, "error": "", "arg": "", "id": id, "version": version}


## 卸载 = 删包目录 (从 mods 数组移除是调用方的事); 目录不存在返回 false
static func uninstall(id: String, dst_root := "user://content") -> bool:
	var dir := dst_root.path_join(id)
	if not DirAccess.dir_exists_absolute(dir):
		return false
	_remove_tree(dir)
	return not DirAccess.dir_exists_absolute(dir)


static func _fail(err: String, tmp: String, arg := "", id := "", version := "") -> Dictionary:
	if tmp != "":
		_remove_tree(tmp)
	return {"ok": false, "error": err, "arg": arg, "id": id, "version": version}


## 包名只许小写字母、数字、下划线 (与目录名一致, ContentDB 按 id 找目录)
static func _id_ok(id: String) -> bool:
	if id == "":
		return false
	for c in id:
		if not c in "abcdefghijklmnopqrstuvwxyz0123456789_":
			return false
	return true


## zip 条目名的硬性要求: 相对路径、无 ..、无反斜杠、非绝对路径 (zip-slip 防护)
static func _entry_ok(p: String) -> bool:
	if p == "" or p.begins_with("/") or p.is_absolute_path() or p.contains("\\") or p.contains(".."):
		return false
	return true


## 全部条目解压到 dst_dir; 返回 "" 或错误码 ("disk"/"limit"); 目录条目 (以 / 结尾) 跳过
## (Godot 4.7 的 ZIPReader.read_file(path) 一次读整个条目, 逐条写盘)
static func _extract(z: ZIPReader, files: PackedStringArray, dst_dir: String) -> String:
	var total := 0
	for f in files:
		var name := String(f)
		if name.ends_with("/"):
			continue
		if not _entry_ok(name):   # 兜底 (外层已查过)
			return "entry"
		var target := dst_dir.path_join(name)
		if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
			return "disk"
		var o := FileAccess.open(target, FileAccess.WRITE)
		if o == null:
			return "disk"
		var b: PackedByteArray = z.read_file(name)
		if b.size() > max_entry_bytes:   # 单条目解压炸弹: 尽早拦 (内存分配已发生, 但不落盘)
			o.close()
			return "limit"
		total += b.size()
		if total > max_total_bytes:
			o.close()
			return "limit"
		o.store_buffer(b)
		o.close()
	return ""


static func _remove_tree(dir: String) -> void:
	if not DirAccess.dir_exists_absolute(dir):
		return
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir.path_join(f))
	for sub in DirAccess.get_directories_at(dir):
		_remove_tree(dir.path_join(sub))
	DirAccess.remove_absolute(dir)


## 目录改名 (原子替换用); fail_rename 是测试注入的失败开关
static func _rename(from: String, to: String) -> bool:
	if fail_rename.is_valid() and fail_rename.call(from, to):
		return false
	return DirAccess.rename_absolute(from, to) == OK
