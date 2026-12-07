# SPDX-License-Identifier: GPL-3.0-only
class_name PckPaths
extends RefCounted
## 市场 / 导入 mod 的素材 .pck 路径黑名单 (docs/设计_mod市场.md §8.4)。
## 只读 PCK 头部目录, 不加载包; 未知格式版本一律拒绝。
## 返回 "" = 通过, 否则为 ASCII 错误码 ("open" / "format" / "path")。

const MAGIC := 0x43504447   # "GDPC" (little-endian)
const MAX_FILES := 50000
const MAX_PATH := 4096


static func check(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "open"
	if f.get_length() < 128:
		return "format"
	if f.get_32() != MAGIC:
		return "format"
	if f.get_32() != 4:   # Godot 4.7 PCK 格式; 旧/未知版本不猜
		return "format"
	f.seek(32)   # 目录偏移 (u64): magic + version + 3 个版本号 + flags + file_base 之后
	var dir_offset := f.get_64()
	var total := f.get_length()
	if dir_offset < 128 or dir_offset >= total:
		return "format"
	f.seek(dir_offset)
	var count := f.get_32()
	if count < 0 or count > MAX_FILES:
		return "format"
	for i in count:
		var plen := f.get_32()
		if plen <= 0 or plen > MAX_PATH:
			return "format"
		var bytes := f.get_buffer(plen)
		var z := bytes.find(0)
		if z >= 0:
			bytes = bytes.slice(0, z)
		var raw := bytes.get_string_from_utf8()
		# 跳过 offset / size / md5 / flags
		f.get_64()
		f.get_64()
		f.get_buffer(16)
		f.get_32()
		if not allowed(raw):
			return "path"
	return ""


static func allowed(raw: String) -> bool:
	var p := raw.replace("\\", "/")
	if p.begins_with("res://"):
		p = p.substr(6)
	if p == "" or p.begins_with("/") or p.contains(".."):
		return false
	var low := p.to_lower()
	if low == "project.godot":
		return false
	for suffix in [".gd", ".gdc", ".remap", ".import", ".cfg"]:
		if low.ends_with(suffix):
			return false
	for prefix in ["engine/", "tests/", "content/"]:
		if low.begins_with(prefix):
			return false
	return true
