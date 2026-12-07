# SPDX-License-Identifier: GPL-3.0-only
class_name ModStore
extends RefCounted
## user://settings.json 里 "mods" 键的读写: 启用的内容包 id 列表 (顺序 = 加载顺序, 后者覆盖前者;
## Content._ready 读的就是它)。全静态、纯文件读写; 合并写入不动别的键
## (照 UserPaths.save_choice 的模式, Game.save_settings 同样按键合并, 双方不会互相冲掉)。
## 路径参数供测试注入沙盒。引擎层不引用任何 autoload。

const SETTINGS := "user://settings.json"
const KEY_MODS := "mods"


static func _read(path: String) -> Dictionary:
	var d = SaveFile.read_json(path)
	return d if d is Dictionary else {}


static func _write(d: Dictionary, path: String) -> bool:
	return SaveFile.write_json(path, SaveFile.stamp(d, "settings"))


## 数组里只留非空字符串 (手改设定文件混进坏元素时丢掉, 不让加载出错; Content._ready 的 "mods" 同款处理)
static func _strings(v) -> Array:
	if not v is Array:
		return []
	return (v as Array).filter(func(x): return x is String and String(x) != "")


## 启用的改动包 id (顺序 = 加载顺序)
static func enabled_ids(path := SETTINGS) -> Array:
	return _strings(_read(path).get(KEY_MODS, []))


## 整表写入 (调序用); 非法元素被过滤
static func set_enabled(ids: Array, path := SETTINGS) -> bool:
	var d := _read(path)
	d[KEY_MODS] = _strings(ids)
	return _write(d, path)


## 在列表里 -> 移除; 不在 -> 尾部追加 (安装完默认启用)
static func toggle(id: String, path := SETTINGS) -> bool:
	var ids := enabled_ids(path)
	if ids.has(id):
		ids.erase(id)
	else:
		ids.append(id)
	var d := _read(path)
	d[KEY_MODS] = ids
	return _write(d, path)
