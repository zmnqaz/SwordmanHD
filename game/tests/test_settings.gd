# SPDX-License-Identifier: GPL-3.0-only
extends "res://tests/test_base.gd"
## 设定项 (engine/settings/settings_schema.gd): 缺省、校验、旧设定文件兼容、步进; 布局表里 F10 面板元素齐全

func test_defaults_cover_every_row():
	var d := SettingsSchema.defaults()
	var valued := SettingsSchema.ROWS.filter(func(r): return r["kind"] != "action" and r["kind"] != "live")
	eq(d.size(), valued.size() + 3, "每个有值的行都有缺省, 另有 pad_map / key_map / touch_layout (手柄、键盘覆盖项与虚拟键布局, 不是行)")
	eq(d["music"], 10, "音乐缺省 10 (原版音量)")
	eq(d["gfx"], "hd", "画质缺省高清")
	eq(d["fullscreen"], 0, "缺省窗口")
	for r in SettingsSchema.ROWS:
		check(SettingsSchema.row_desc(r) != "" and SettingsSchema.label_of(r) != "", "%s 有说明" % r["key"])


func test_old_settings_file_is_compatible():
	# 旧版只有四个键 (值可能来自 JSON, 整数读回为 float)
	var s := SettingsSchema.sanitize({"music": 3.0, "sfx": 0, "gfx": "orig", "font": "pixel"})
	eq(s["music"], 3, "旧音量保留")
	eq(s["gfx"], "hd", "画质固定高清: 旧设定文件里的原版画质作废")
	eq(s["font"], "kai", "旧字体值 (pixel / pixel_smooth) 不在清单里, 回退缺省字库字体")
	eq(SettingsSchema.sanitize({"font": "pixel_smooth"})["font"], "kai")
	eq(s["win"], 0, "窗口大小缺省 0 = 自动")
	eq(s["aspect"], "auto", "画面比例缺省自适应")
	eq(s["tex"], "auto", "新键取缺省")


func test_sanitize_rejects_bad_values():
	var s := SettingsSchema.sanitize({"music": 99, "sfx": "x", "gfx": "ultra", "win": 9, "fullscreen": "1", "tex": 4})
	eq(s["music"], 10, "音量夹到 10")
	eq(s["sfx"], 10, "类型不对取缺省")
	eq(s["gfx"], "hd", "未知选项取缺省")
	eq(s["win"], 0, "越界档取缺省 (自动)")
	eq(s["fullscreen"], 0, "字符串不当数值")
	eq(s["tex"], "auto", "数值不当字符串选项")


## 设定面板里去掉的项 (画质/贴图精度/画面比例/地图飘字): 数据仍在 (命令行/QA 可写 Game.settings), 但设定文件里存的旧值一律作废取缺省
func test_hidden_rows_ignore_saved_values():
	var s := SettingsSchema.sanitize({"tex": "6", "aspect": "keep", "gfx": "orig", "music": 3})
	eq([s["tex"], s["aspect"], s["gfx"]], ["auto", "auto", "hd"], "旧设定文件里隐藏项的值作废")
	eq(s["music"], 3, "可见项照常读")
	var keys := []
	for r in SettingsSchema.shown_rows():
		keys.append(r["key"])
	for k in ["tex", "aspect", "gfx"]:
		check(not keys.has(k), "面板不显示 %s" % k)
	keys = keys.filter(func(k): return k != "face_style")   # 头像风格只有装了港漫 mod (mod/face_hk.pck) 才列, 带资源包跑测试时会出现
	eq(keys, ["lang", "font", "game_speed", "sound", "display", "controls", "feature", "guide", "save_loc", "mods", "about"], "主菜单项与顺序 (用户 2026-10-29 指定, 2026-11-02 把隐藏宝箱 / 战场坐标 / 整理行囊和新加的成长收进「特色功能」): 语言 字体 [游戏速度, 2026-10-31 加] [头像风格] 声音 图像显示 控制器设置 [特色功能, 2026-11-03 起含录像回放] 游戏攻略 [2026-10-30 加] 存档位置 [2026-11-06 加] Mod包管理 关于; 没有画质项")
	eq(SettingsSchema.shown_rows("sound").map(func(r): return r["key"]), ["music", "sfx"], "「声音」二级菜单: 音乐 / 音效")
	eq(SettingsSchema.shown_rows("display").map(func(r): return r["key"]), ["fullscreen", "win", "hq", "diag"], "「显示」二级菜单: 窗口模式 / 分辨率 / 贴图精度 / 画质诊断")
	eq(SettingsSchema.shown_rows("controls").map(func(r): return r["key"]), ["key_edit", "pad_preset", "pad_edit"], "「控制器」二级菜单: 键盘按键 / 手柄预设 / 手柄按键")
	eq(SettingsSchema.shown_rows("feature").map(func(r): return r["key"]), ["show_hidden", "chest_tip", "growth", "coord", "bag_sort", "record", "replay"], "「特色功能」二级菜单 (用户 2026-11-02 / 11-03 / 11-04 / 11-05 指定): 隐藏宝箱 / 宝箱内容 / 成长 / 坐标 / 整理行囊 / 战场录像开关 / 录像回放")
	eq(SettingsSchema.label_of(SettingsSchema.row("sound")), "声音设置", "主菜单「声音」改叫「声音设置」(用户 2026-11-03 指定, 与控制器设置 / 隐藏宝箱设置一致)")


## 窗口大小自动: 屏幕可用区域放得下的最大档 (16:10, 留标题栏), 放不下用最小档
func test_resolution_row_default_auto_and_manual_choices():
	eq(SettingsSchema.row("win")["def"], 0, "分辨率缺省自动")
	eq(SettingsSchema.sanitize({"win": 1600.0})["win"], 1600, "手选 1600 保留 (JSON 读回的 1600.0)")
	eq(SettingsSchema.sanitize({"win": 1920})["win"], 1920)
	eq(SettingsSchema.sanitize({"win": 777})["win"], 0, "不在档里取自动")
	eq(SettingsSchema.text_of("win", 0), "自动", "显示文字")
	eq(SettingsSchema.text_of("win", 1920), "1920x1200")
	eq(SettingsSchema.label_of(SettingsSchema.row("win")), "分辨率")


func test_auto_win_picks_largest_fitting_size():
	eq(SettingsSchema.auto_win(Vector2i(3840, 2160)), 1920, "4K: 最大档")
	eq(SettingsSchema.auto_win(Vector2i(1920, 1080)), 1280, "1080p 可用高度放不下 1600x1000 (标题栏), 取 1280x800")
	eq(SettingsSchema.auto_win(Vector2i(2560, 1440)), 1920, "1440p: 放得下 1920x1200")
	eq(SettingsSchema.auto_win(Vector2i(1920, 1200)), 1600, "1920x1200 屏: 1920 宽放不下 (留边框), 取 1600x1000")
	eq(SettingsSchema.auto_win(Vector2i(1366, 768)), 1280, "小屏也不低于最小档")


func test_step_cycles_and_clamps():
	eq(SettingsSchema.step("music", 10, 1), 10, "音量到头停住")
	eq(SettingsSchema.step("music", 0, -1), 0, "音量到底停住")
	eq(SettingsSchema.step("music", 5, 1), 6, "音量 +1")
	eq(SettingsSchema.step("tex", "6", 1), "auto", "选项循环到头")
	eq(SettingsSchema.step("tex", "auto", -1), "6", "选项反向循环")
	eq(SettingsSchema.step("gfx", "hd", 1), "orig", "两项互切")
	eq(SettingsSchema.step("aspect", "auto", 1), "keep", "画面比例两项互切")


func test_win_sizes_are_16_10_and_not_below_min():
	var min_w: int = ScreenLayout.MIN_WINDOW.x
	for o in SettingsSchema.row("win")["options"]:
		if int(o["v"]) == 0:
			continue   # 0 = 自动 (按屏幕挑下面这几档之一, 见 auto_win)
		var sz := SettingsSchema.win_size(int(o["v"]))
		eq(sz.x * 10, sz.y * 16, "%d 是 16:10" % int(o["v"]))
		check(sz.x >= min_w and sz.y >= ScreenLayout.MIN_WINDOW.y, "%d 不小于最小窗口 1280x800" % int(o["v"]))
	eq(SettingsSchema.win_size(1280), Vector2i(1280, 800), "标准档 = 视口大小")
	eq(SettingsSchema.def_of(SettingsSchema.row("win")), 0, "缺省 0 = 自动")


func test_settings_layout_elements():
	for id in ["settings.panel", "settings.title", "settings.hint", "settings.row", "settings.value", "settings.button",
			"settings.desc", "settings.cursor", "settings.arrow", "settings.bar"]:
		check(UiLayout.has(id), "布局表有 " + id)
	eq(UiLayout.validate().size(), 0, "布局表校验无错")
	# 全部行 + 说明放得进面板
	var vis := SettingsPanel.visible_rows()
	var last_y := UiLayout.at("settings.row", vis - 1).y + UiLayout.size_of("settings.row").y
	check(last_y <= UiLayout.at("settings.desc").y, "最后一个可见行不压说明")
	check(SettingsSchema.ROWS.size() + 2 > vis, "项目比版面长: 靠滚动显示 (列表滚动由 SettingsPanel._scroll_to_sel 负责)")
	check(UiLayout.at("settings.desc").y + UiLayout.size_of("settings.desc").y <= UiLayout.size_of("settings.panel").y, "说明在面板内")


func test_window_size_follows_aspect():
	# 窗口大小各档按当前画面比例换算 (--aspect): 单一来源, 设定面板与命令行预览一致
	var sl = ScreenLayout
	var old: float = sl.aspect
	sl.aspect = 0.0
	eq(sl.window_size_for(Vector2i(1920, 1200)), Vector2i(1920, 1200), "无 --aspect 原样")
	sl.aspect = 16.0 / 9.0
	eq(sl.window_size_for(Vector2i(1280, 800)), Vector2i(1424, 800), "16:9 加宽, 高不变 (356x200 逻辑)")
	var s: Vector2i = sl.window_size_for(Vector2i(1920, 1200))
	eq(s.y, 1200, "宽屏高不变")
	eq(s.x % 6, 0, "取整到原版像素整数倍")
	sl.aspect = 4.0 / 3.0
	eq(sl.window_size_for(Vector2i(1280, 800)), Vector2i(1280, 960), "4:3 加高窗口 (自适应下画面仍 320x200, 上下留黑边)")
	sl.aspect = old


func test_window_fit_and_center():
	var sl = ScreenLayout
	eq(sl.fit_size(Vector2i(1920, 1200), Vector2i(3290, 1862)), Vector2i(1920, 1200), "放得下原样")
	var f: Vector2i = sl.fit_size(Vector2i(1920, 1200), Vector2i(1600, 900))
	check(f.x <= 1600 and f.y <= 900, "放不下缩进可用区")
	check(absf(float(f.x) / f.y - 1.6) < 0.01, "缩小保持 16:10")
	eq(sl.center_pos(Vector2i(1920, 1200), Rect2i(134, 64, 3290, 1862)), Vector2i(819, 395), "可用区内居中")
	eq(sl.center_pos(Vector2i(2000, 1300), Rect2i(0, 40, 1000, 700)), Vector2i(0, 40), "放不下贴左上, 标题栏不出屏")


func test_display_mult_from_window():
	# 贴图倍数按窗口像素换算: 与 canvas_items 的缩放系数一致 (keep 留边时取小的一边)
	var sl = ScreenLayout
	eq(sl.display_mult_of(Vector2(1280, 800)), 4.0, "标准窗口 4 倍")
	eq(sl.display_mult_of(Vector2(1920, 1200)), 6.0, "1920x1200 = 6 倍")
	eq(sl.display_mult_of(Vector2(960, 600)), 3.0, "小窗 3 倍")
	eq(sl.display_mult_of(Vector2(3424, 1926)), 4.0 * 1926.0 / 800.0, "全屏 16:9 以高为准")


func test_font_row_from_manifest():
	var r := SettingsSchema.row("font")
	check(not r.is_empty(), "有字体项")
	var opts := SettingsSchema.options_of(r)
	check(opts.size() >= 3, "清单里至少 3 个字体")
	eq(SettingsSchema.defaults()["font"], "kai", "缺省是霞鹜文楷")
	eq(SettingsSchema.sanitize({"font": "kai"})["font"], "kai", "合法字体保留")
	eq(SettingsSchema.sanitize({"font": "pixel"})["font"], "kai", "旧点阵值回退缺省")
	eq(SettingsSchema.sanitize({"font": 3})["font"], "kai", "类型不对回退缺省")
	eq(SettingsSchema.sanitize({})["font"], "kai", "缺失取缺省")
	eq(SettingsSchema.step("font", "sans", 1), opts[1]["v"], "字体选项循环")
	eq(SettingsSchema.step("font", opts[opts.size() - 1]["v"], 1), "sans", "循环回头")
	check(SettingsSchema.desc_of("font", "kai").length() > SettingsSchema.row_desc(SettingsSchema.row("font")).length(), "说明带当前字体的一句话")


## 限定语言的字体 (清单里写了 lang, 如只繁体): 设定文件里存了它, 别的语言下不被当成非法值丢掉 (切回该语言恢复), 显示实际在用的缺省字体。
## 用一条临时塞进清单的假字体测 (原版点阵 / Fusion Pixel 都不分简繁了)
func test_language_limited_font_is_kept():
	var fake := {"id": "zz_hant_only", "name": "仅繁体测试", "file": "res://content/remake/ui_theme/fonts.json", "lang": "hant", "baseline_in_cell": 10.75, "order": 999}
	var old_list: Array = UiFonts._list.duplicate()
	var old_loaded: bool = UiFonts._loaded
	UiFonts._ensure()
	UiFonts._list = UiFonts._list + [fake]
	var before: String = Content.lang
	Content.set_lang("hans")
	eq(SettingsSchema.sanitize({"font": "zz_hant_only"})["font"], "zz_hant_only", "简体下也保留已存的选择")
	eq(SettingsSchema.text_of("font", "zz_hant_only"), String(UiFonts.get_or_default("zz_hant_only")["name"]), "显示实际在用的字体名")
	check(not SettingsSchema.options_of(SettingsSchema.row("font")).any(func(o): return o["v"] == "zz_hant_only"), "简体下选项里没有")
	Content.set_lang(before)
	UiFonts._list = old_list
	UiFonts._loaded = old_loaded


## 键盘按键设置所有平台都列: 安卓掌机的实体按键、外接键盘上报的都是键盘按键 (2026-10-31)
func test_key_edit_row_listed_on_every_platform():
	check(not SettingsSchema.row("key_edit").has("needs"), "key_edit 没有平台条件")
	check(SettingsSchema.shown_rows("controls").any(func(r): return r["key"] == "key_edit"), "控制器设置里有键盘按键设置")


func test_aspect_mode_expands_non_16_10_windows():
	var sl = ScreenLayout
	check(sl.expands(Vector2i(1600, 900), "auto"), "16:9 自适应加宽")
	check(sl.expands(Vector2i(2560, 1080), "auto"), "21:9 自适应加宽")
	check(not sl.expands(Vector2i(1920, 1200), "auto"), "16:10 不扩展")
	check(sl.expands(Vector2i(1280, 960), "auto"), "4:3 自适应加高")
	check(not sl.expands(Vector2i(1600, 900), "keep"), "原版 16:10 模式不扩展")


## 剧情镜头换到加高 / 加宽的视口: 扩展部分不越出地图, 原版自己越界的照旧
func test_extend_cam_stays_in_map():
	var sl = ScreenLayout
	var map := Vector2(640, 480)
	check(sl.extend_cam(Vector2(100, 100), Vector2(320, 240), map) == Vector2(100, 80), "地图中间: 居中扩展")
	check(sl.extend_cam(Vector2(100, 280), Vector2(320, 240), map) == Vector2(100, 240), "停在地图底边: 扩展部分不越过底边")
	check(sl.extend_cam(Vector2(100, 0), Vector2(320, 240), map) == Vector2(100, 0), "停在地图顶边: 不越过顶边")
	check(sl.extend_cam(Vector2(100, 290), Vector2(320, 240), map) == Vector2(100, 250), "原版越界 10 像素: 照旧越界, 不再多")
	check(sl.extend_cam(Vector2(0, 0), Vector2(356, 200), Vector2(320, 200)) == Vector2(-18, 0), "地图比视口小: 不夹 (调用方居中)")


func test_min_window_clamps_old_small_sizes():
	var sl = ScreenLayout
	eq(sl.MIN_WINDOW, Vector2i(1280, 800), "最小窗口 1280x800")
	eq(sl.window_size_for(Vector2i(960, 600)), Vector2i(1280, 800), "旧 960x600 回退 1280x800")


func test_new_rows_defaults_and_validation():
	var d := SettingsSchema.defaults()
	eq(d["show_hidden"], 0, "隐藏宝箱缺省关 (与原版一致)")
	eq(d["coord"], 0, "格子坐标缺省关")
	eq(d["pad_preset"], "std", "手柄预设缺省标准")
	eq(d["pad_map"], {}, "手柄覆盖项缺省为空")
	var s := SettingsSchema.sanitize({"show_hidden": 1.0, "coord": 1.0, "pad_preset": "swap", "pad_map": {"info": 5.0}})
	eq(s["show_hidden"], 1, "JSON 读回的 1.0")
	eq(s["coord"], 1, "JSON 读回的 1.0")
	eq(s["pad_preset"], "swap")
	eq(s["pad_map"], {"info": 5})
	var bad := SettingsSchema.sanitize({"show_hidden": 7, "coord": "x", "pad_preset": "???", "pad_map": 3})
	eq(bad["show_hidden"], 0, "越界取缺省")
	eq(bad["coord"], 0, "未知取缺省")
	eq(bad["pad_preset"], "std", "未知预设取缺省")
	eq(bad["pad_map"], {}, "pad_map 不是字典取空")
	var old := SettingsSchema.sanitize({"music": 3, "gfx": "orig"})
	eq([old["show_hidden"], old["coord"], old["pad_preset"]], [0, 0, "std"], "旧设定文件兼容 (旧版的 grid 键直接忽略)")
	check(not SettingsSchema.sanitize({"grid": "lines"}).has("grid"), "已取消的 grid 设定不再保留")


func test_action_row_has_no_value():
	var r := SettingsSchema.row("pad_edit")
	eq(r["kind"], "action", "手柄按键设置是动作行")
	check(not SettingsSchema.defaults().has("pad_edit"), "动作行不进设定值")
	check(SettingsSchema.label_of(r) != "" and SettingsSchema.row_desc(r) != "", "动作行有名称和说明")
	eq(SettingsSchema.step("show_hidden", 0, 1), 1)
	eq(SettingsSchema.step("coord", 0, 1), 1)
	eq(SettingsSchema.step("coord", 1, 1), 0, "两档循环")
	eq(SettingsSchema.step("pad_preset", "std", 1), "swap")


func test_panel_list_scrolls_with_selection():
	var p := SettingsPanel.new()
	var vis: int = p._vis
	p._n = vis + 6   # 主菜单现在比一屏短 (声音 / 图像显示 / 控制器设置收进了二级菜单), 滚动机制用人为加长的条目数来测
	var total: int = p.total()
	check(total > vis, "条目比版面行数多")
	p._sel = 0
	p._scroll_to_sel()
	eq(p._top, 0, "选第一项: 不滚")
	eq(p.slot_of(0), 0)
	p._sel = vis - 1
	p._scroll_to_sel()
	eq(p._top, 0, "选最后一个可见行: 不滚")
	p._sel = vis
	p._scroll_to_sel()
	eq(p._top, 1, "选到下一行: 列表上滚一行")
	eq(p.slot_of(vis), vis - 1, "选中项落在最后一行")
	eq(p.slot_of(0), -1, "滚出去的条目不可见")
	p._sel = total - 1
	p._scroll_to_sel()
	eq(p._top, total - vis, "选最后一项: 滚到底")
	p._sel = 0
	p._scroll_to_sel()
	eq(p._top, 0, "回到第一项: 滚回顶 (到头循环)")
	p.free()


# ---------------------------------------------------------------- 两层与写入入口 (SettingsSchema.set_value 等)

class Flow:
	extends SceneFlow
	var applied := 0
	var saved := 0
	func apply_settings() -> void:
		applied += 1
	func save_settings() -> void:
		saved += 1


func _gc(saved := {}, overrides := {}) -> GameContext:
	var gc := GameContext.new()
	gc.flow = Flow.new()
	SettingsSchema.load_layers(gc, saved, overrides)
	return gc


## 命令行覆盖值只进覆盖层: 读到的是合并值, 持久层 (写盘的内容) 不含它; 改别的项存盘也不会把它带进去
func test_override_layer_is_not_persisted():
	var gc := _gc({"music": 3, "lang": "hans"}, {"lang": "hant", "coord": 1, "gfx": "orig"})
	eq([gc.settings["lang"], gc.settings["coord"], gc.settings["gfx"]], ["hant", 1, "orig"], "生效值带覆盖 (隐藏项 gfx 也可临时改)")
	eq([gc.settings_saved["lang"], gc.settings_saved["coord"], gc.settings_saved["gfx"]], ["hans", 0, "hd"], "持久层不含覆盖值")
	check(SettingsSchema.set_value(gc, "music", 5), "改音乐")
	eq(gc.settings_saved["music"], 5, "改的项进持久层")
	eq(gc.settings_saved["lang"], "hans", "存盘内容仍不含命令行语言")
	eq(gc.settings["lang"], "hant", "本次运行仍按命令行语言")
	eq([(gc.flow as Flow).applied, (gc.flow as Flow).saved], [1, 1], "写入入口: 生效一次、存盘一次")
	SettingsSchema.set_value(gc, "lang", "hant")
	eq(gc.settings_saved["lang"], "hant", "用户亲手改被覆盖的项: 以用户为准写进持久层")
	check(not gc.settings_override.has("lang"), "该项覆盖去掉")


func test_set_override_applies_without_saving():
	var gc := _gc()
	check(SettingsSchema.set_override(gc, "music", 4), "临时改音乐")
	eq([gc.settings["music"], gc.settings_saved["music"]], [4, 10], "生效值变, 持久层不变")
	eq([(gc.flow as Flow).applied, (gc.flow as Flow).saved], [1, 0], "生效但不存盘")
	check(not SettingsSchema.set_override(gc, "music", "loud"), "非法值拒绝")
	eq(gc.settings["music"], 4)


## 覆盖值与写入值同设定文件一样校验: 非法的丢掉 (取持久层的值), 音量夹到 0~10
func test_invalid_values_are_sanitized():
	var gc := _gc({"music": 3}, {"lang": "xx", "font": "nope", "coord": 7, "show_hidden": 1, "aspect": 3, "music": 99.0})
	eq([gc.settings["lang"], gc.settings["font"], gc.settings["coord"], gc.settings["aspect"]], ["hans", "kai", 0, "auto"], "非法覆盖值忽略")
	eq(gc.settings["show_hidden"], 1, "合法覆盖值保留")
	eq(gc.settings["music"], 10, "音量覆盖夹到 10")
	check(not gc.settings_override.has("lang") and not gc.settings_override.has("coord"), "非法值不进覆盖层")
	var f: Flow = gc.flow
	check(not SettingsSchema.set_value(gc, "win", 777), "不在档里的分辨率拒绝")
	check(not SettingsSchema.set_value(gc, "nope", 1), "未知键拒绝")
	check(not SettingsSchema.set_value(gc, "pad_edit", 1), "动作行没有值")
	eq([gc.settings["win"], f.applied, f.saved], [0, 0, 0], "拒绝时不改不生效不存盘")
	check(SettingsSchema.set_value(gc, "win", 1600.0), "JSON 式 1600.0 合法")
	eq(gc.settings["win"], 1600)
	SettingsSchema.set_value(gc, "pad_map", {"info": 5.0, "bogus": 3})
	eq(gc.settings["pad_map"], {"info": 5}, "pad_map 按预设校验")


func test_preset_change_clears_pad_map_and_reset_all_clears_layers():
	var gc := _gc({"pad_map": {"info": 5}}, {"lang": "hant"})
	SettingsSchema.set_value(gc, "pad_preset", "std")
	eq(gc.settings["pad_map"], {"info": 5}, "预设没变: 逐键自定义保留")
	SettingsSchema.set_value(gc, "pad_preset", "swap")
	eq([gc.settings["pad_map"], gc.settings_saved["pad_map"]], [{}, {}], "换预设清掉逐键自定义")
	SettingsSchema.set_value(gc, "music", 2)
	SettingsSchema.reset_all(gc)
	eq(gc.settings, SettingsSchema.defaults(), "还原预设: 生效值全缺省")
	eq(gc.settings_saved, SettingsSchema.defaults(), "持久层全缺省")
	eq(gc.settings_override, {}, "命令行覆盖一并清掉")


## 战场系统菜单「声音」开关: 关 = 0, 开 = 恢复关之前的值, 没有就取设定缺省 (不再写死 8)
func test_volume_toggle_restores_previous_value():
	var gc := _gc({"music": 6})
	SettingsSchema.toggle_volume(gc, "music")
	eq([gc.settings["music"], gc.settings_saved["music"]], [0, 0], "关 = 0 并存盘")
	SettingsSchema.toggle_volume(gc, "music")
	eq(gc.settings["music"], 6, "开 = 恢复关之前的 6")
	eq((gc.flow as Flow).saved, 2, "每次切换都存盘")
	var gc2 := _gc({"sfx": 0})
	SettingsSchema.toggle_volume(gc2, "sfx")
	eq(gc2.settings["sfx"], SettingsSchema.row("sfx")["def"], "从没开过: 取设定缺省")
	eq(gc2.settings["sfx"], 10)


## 守卫: 引擎/组装层不得绕过写入入口直接改设定字典 (gc.settings[k] = v / Game.settings[k] = v)
func test_no_direct_settings_writes():
	var re := RegEx.create_from_string("settings(_saved|_override)?\\s*\\[[^\\]]*\\]\\s*=[^=]")
	var files := []
	for dir in ["res://engine", "res://scripts"]:
		_scan_gd(dir, files)
	var bad := []
	for f in files:
		if f == "res://engine/settings/settings_schema.gd":
			continue
		var n := 0
		for line in FileAccess.get_file_as_string(f).split("\n"):
			n += 1
			if re.search(line.split("#")[0]) != null:
				bad.append("%s:%d" % [f, n])
	eq(bad, [], "设定写入走 SettingsSchema.set_value / set_override / reset_all")


func _scan_gd(dir: String, out: Array) -> void:
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		_scan_gd(dir.path_join(d), out)


## 二级菜单「控制器」的「还原预设」只复位本组 (手柄预设 + 逐键覆盖 + 键盘覆盖), 不动音量 / 语言等别的设定
func test_reset_group_controls_only_touches_controls():
	var gc := _gc({"pad_preset": "swap", "pad_map": {"info": 5}, "key_map": {"menu": 81}, "music": 2, "coord": 1})
	SettingsSchema.reset_group(gc, "controls")
	eq([gc.settings["pad_preset"], gc.settings["pad_map"], gc.settings["key_map"]], ["std", {}, {}], "手柄预设 / 逐键覆盖 / 键盘覆盖恢复缺省")
	eq([gc.settings["music"], gc.settings["coord"]], [2, 1], "别的设定不动")
	eq([gc.settings_saved["pad_preset"], gc.settings_saved["music"]], ["std", 2], "持久层同步")
	check(gc.flow.saved > 0, "存盘了")


## 「控制器」入口: 主菜单一行, 确认后打开同一个面板类的二级菜单 (只列键盘 / 手柄行, 标题 = 控制器, 自己的 _n)
func test_controls_row_opens_submenu_with_its_own_rows():
	var gc := _gc()
	var sp := SettingsPanel.new()
	sp.gc = gc
	var sub := SettingsPanel.new()
	sub.gc = gc
	sub._group = "controls"
	eq(sub._srows().map(func(r): return r["key"]), ["key_edit", "pad_preset", "pad_edit"], "二级菜单的行")
	check(sp._srows().map(func(r): return r["key"]).has("controls"), "主菜单有「控制器」入口行")
	check(not sp._srows().map(func(r): return r["key"]).has("pad_preset"), "手柄预设不在主菜单")
	eq(UiStrings.t("settings.controls.title"), "控制器设置", "二级菜单标题")
	sp.free()
	sub.free()


## 端到端: 主菜单确认「控制器」→ 打开二级菜单 (兄弟节点, 主菜单先藏), 取消回到主菜单; 二级菜单里的「还原预设」只复位本组
func test_controls_submenu_opens_and_returns():
	var Router = load("res://engine/input/input_router.gd")
	var tree := Engine.get_main_loop() as SceneTree
	var gc := _gc({"pad_preset": "swap", "music": 4})
	var sp := SettingsPanel.new()
	sp.gc = gc
	sp.router = Router.new()
	tree.root.add_child(sp)
	sp.open()
	var idx: int = sp._srows().map(func(r): return r["key"]).find("controls")
	check(idx >= 0, "主菜单里有「控制器」")
	sp._sel = idx
	sp.ui_action(UiAction.new(UiAction.CONFIRM, "key"))
	var sub: SettingsPanel = null
	for c in tree.root.get_children():
		if c is SettingsPanel and c != sp and c._group == "controls":
			sub = c
	check(sub != null, "二级菜单作为兄弟节点打开")
	if sub != null:
		eq(sub._n, SettingsSchema.shown_rows("controls").size(), "二级菜单只有自己的行")
		check(not sp.visible and sub.visible, "主菜单先藏起来, 二级菜单显示")
		sub._sel = sub._n   # 「还原预设」
		sub.ui_action(UiAction.new(UiAction.CONFIRM, "key"))
		eq([gc.settings["pad_preset"], gc.settings["music"]], ["std", 4], "二级菜单的还原预设: 手柄预设复位, 音量不动")
		sub.ui_action(UiAction.new(UiAction.CANCEL, "key"))
		await tree.process_frame
		await tree.process_frame
		check(sp.visible, "关掉二级菜单后回到主菜单")
		check(not is_instance_valid(sub) or sub.is_queued_for_deletion(), "二级菜单已释放")
	sp.closed.emit(true)
	await tree.process_frame
	await tree.process_frame


## 端到端: 主菜单 → 「显示」二级菜单 → 画质诊断 (三层), 每层关掉都回到上一层; 二级菜单里的行是窗口模式 / 分辨率 / 画质诊断
func test_display_submenu_reaches_diag_and_returns():
	var Router = load("res://engine/input/input_router.gd")
	var tree := Engine.get_main_loop() as SceneTree
	var gc := _gc({"win": 1600})
	gc.diag_info = Callable()
	var sp := SettingsPanel.new()
	sp.gc = gc
	sp.router = Router.new()
	tree.root.add_child(sp)
	sp.open()
	sp._sel = sp._srows().map(func(r): return r["key"]).find("display")
	sp.ui_action(UiAction.new(UiAction.CONFIRM, "key"))
	var sub: SettingsPanel = null
	for c in tree.root.get_children():
		if c is SettingsPanel and c != sp and c._group == "display":
			sub = c
	check(sub != null, "「显示」二级菜单打开")
	if sub != null:
		eq(sub._srows().map(func(r): return r["key"]), ["fullscreen", "win", "hq", "diag"], "二级菜单的行")
		eq(UiStrings.t("settings.fullscreen.label"), "窗口模式", "里面那一行不再和菜单同名叫「显示」")
		sub._sel = sub._srows().map(func(r): return r["key"]).find("diag")
		sub.ui_action(UiAction.new(UiAction.CONFIRM, "key"))
		var dp: DiagPanel = null
		for c in tree.root.get_children():
			if c is DiagPanel:
				dp = c
		check(dp != null and not sub.visible, "画质诊断打开, 二级菜单先藏")
		if dp != null:
			await tree.create_timer(DiagPanel.GUARD + 0.05).timeout
			dp.ui_action(UiAction.new(UiAction.CANCEL, "key"))
			await tree.process_frame
			await tree.process_frame
			check(sub.visible, "关掉诊断回到「显示」二级菜单")
		sub.ui_action(UiAction.new(UiAction.CANCEL, "key"))
		await tree.process_frame
		await tree.process_frame
		check(sp.visible, "关掉二级菜单回到主菜单")
	sp.closed.emit(true)
	await tree.process_frame
	await tree.process_frame


## 贴图精度 (hq): 缺省自动, 选项 自动 / 6 / 4 / 3 步进循环, 非法值取缺省; 启动时 Assets 直接读设定文件定生成倍数 (非法 / 缺文件 = 自动)
func test_texture_quality_row_and_saved_scale():
	eq(SettingsSchema.defaults()["hq"], 0, "缺省自动")
	eq([SettingsSchema.step("hq", 0, 1), SettingsSchema.step("hq", 6, 1), SettingsSchema.step("hq", 4, 1), SettingsSchema.step("hq", 3, 1)], [6, 4, 3, 0], "自动 → 高 → 中 → 低 → 自动")
	eq(SettingsSchema.sanitize({"hq": 5})["hq"], 0, "非法倍数取缺省")
	eq(SettingsSchema.sanitize({"hq": 4.0})["hq"], 4, "JSON 式 4.0 合法")
	var p := tmp_dir("test_hq_settings.json")
	for case in [[{"hq": 6}, 6], [{"hq": 3.0}, 3], [{"hq": 5}, 0], [{"hq": "6"}, 0], [{"music": 3}, 0]]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string(JSON.stringify(case[0]))
		f.close()
		eq(Assets.saved_hq_scale(p), case[1], "设定文件 %s -> %d" % [JSON.stringify(case[0]), case[1]])
	DirAccess.remove_absolute(p)
	eq(Assets.saved_hq_scale(tmp_dir("no_such_settings_file.json")), 0, "没有设定文件 = 自动")


## 「声音」二级菜单的「还原预设」只复位音乐 / 音效 (缺省 10), 不动别的
func test_reset_group_sound_only_touches_volumes():
	var gc := _gc({"music": 2, "sfx": 3, "coord": 1})
	SettingsSchema.reset_group(gc, "sound")
	eq([gc.settings["music"], gc.settings["sfx"], gc.settings["coord"]], [10, 10, 1], "音量复位, 别的设定不动")


## 加速菜单 (手机加速钮): 档位行都是 game_speed 的合法选项, 文案齐, 选一档 = 设成这档并关闭, 「还原预设」回原速
func test_speed_menu_rows_and_pick():
	var gc := _gc({"game_speed": 20})
	var sp := SettingsPanel.speed_menu(gc, null)
	var rows := sp._srows()
	eq(rows.map(func(r): return r["key"]), SettingsSchema.SPEED_PRESETS.map(func(v): return "speed_%d" % v), "加速菜单只列档位行")
	var legal := SettingsSchema.options_of(SettingsSchema.row("game_speed")).map(func(o): return int(o["v"]))
	for v in SettingsSchema.SPEED_PRESETS:
		check(legal.has(v), "档位 %d 是 game_speed 的合法选项" % v)
	for r in rows:
		check(SettingsSchema.label_of(r) != "" and SettingsSchema.row_desc(r) != "", "%s 有名称和说明" % r["key"])
	check(not sp._srows().any(func(r): return r["key"] == "game_speed"), "档位行之外没有别的")
	check(not SettingsSchema.shown_rows().any(func(r): return String(r["key"]).begins_with("speed_")), "档位行不在设定主菜单里")
	eq(sp._action_value("speed_20"), UiStrings.t("settings.speed.current"), "当前档标「当前」")
	eq(sp._action_value("speed_30"), "", "其它档不标")
	var closed := []
	sp.closed.connect(func(save): closed.append(save))
	sp._activate("speed_40")
	eq(gc.settings["game_speed"], 40, "选 ×4.0 = game_speed 设成 40")
	eq(gc.settings_saved["game_speed"], 40, "存进持久层")
	check(gc.flow.saved > 0 and gc.flow.applied > 0, "生效并存盘")
	eq(closed, [true], "选定后关闭菜单")
	SettingsSchema.reset_group(gc, SettingsSchema.SPEED_GROUP)
	eq(gc.settings["game_speed"], 10, "还原预设 = 回原速")
	sp.free()


## 手机没有窗口大小可选: 「分辨率」行只在桌面列 (needs desktop); 窗口模式仍列
func test_window_size_row_is_desktop_only():
	var rows: Array = SettingsSchema.ROWS.filter(func(r): return r["key"] == "win")
	eq(rows.size(), 1, "有 win 行")
	eq(String(rows[0].get("needs", "")), "desktop", "win 行只在电脑上列")
	eq(SettingsSchema._need_ok("desktop", false, false), not Platform.is_mobile(), "desktop 条件跟平台走")
	var keys := SettingsSchema.shown_rows("display").map(func(r): return r["key"])
	check(keys.has("fullscreen"), "窗口模式 / 全屏行手机上也在")


## 面板下方说明框 (布局表 settings.desc) 放得下每一行的说明 (含选项自带的那句), 简繁都查: 超过框高的行会被截掉或压到别的元素上
func test_every_desc_fits_desc_box():
	var spec := UiLayout.el("settings.desc")
	var max_lines := int(float(spec["size"][1]) / float(spec["text"]["line_height"]))
	for lang in ["hans", "hant"]:
		Content.set_lang(lang)
		UiStrings.reload()
		for r in SettingsSchema.ROWS:
			var texts := [SettingsSchema.row_desc(r)]
			for o in SettingsSchema.options_of(r):
				texts.append(SettingsSchema.desc_of(r["key"], o["v"]))
			for s in texts:
				var t := UiText.make("settings.desc", s)
				check(t.lines.size() <= max_lines, "%s %s 说明 %d 行 > %d 行: %s" % [lang, r["key"], t.lines.size(), max_lines, s])
				t.free()
	Content.set_lang("hans")
	UiStrings.reload()
