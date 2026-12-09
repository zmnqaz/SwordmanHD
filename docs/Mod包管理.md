# Mod 包管理

入口：**设定菜单**（桌面按 F10；战场系统菜单里的「設定」；手机设置钮）→「Mod包管理」。

## 已安装页

只列出 `user://content/` 里的玩家 Mod（随程序发布的内置包不列出，也不能在这里启停）。

- 确认：启用 / 停用（改动重启游戏后生效）
- 左右：调整加载顺序（后面的覆盖前面的，仅已启用的包）
- 查看：卸载（确认后删除目录）

启动时内容包加载失败的原因会显示在本页顶部。

## 从本地导入 zip

在「已安装」页选「从本地导入 Mod（zip）」：

- Android 打开系统文件选择器（SAF），桌面用系统文件对话框；
- 安装到 `user://content/<包名>/`，默认启用；
- 安装完成后需要重启游戏。

zip 根下必须是 `manifest.json`；关卡/剧情放 `stages/`、`scripts/`、`data/`，自己的新素材放 `assets/`，素材 `.pck` 放 `packs/`。字段与打包规则见[内容格式 §15](内容格式.md)。

## 素材 pck

重启时 `ResPacks` 会按启用顺序挂载 `user://content/<包名>/packs/*.pck`，挂载名是 `mod/<包名>__<文件名>`。

- 包自己的新素材直接放 `assets/`（原样 png/wav），由 `ContentDB` 建立覆盖索引；
- `.pck` 只用于覆盖现有资源（`res://mod/<名字>/`、`res://common/`、`res://hd/` 等）；
- 安装时解析 pck 头部并检查路径黑名单：含脚本、`project.godot`、`engine/`、`tests/`、`content/` 等路径的 pck 会被拒绝。

## 手动安装

也可以把 zip 解压到 `user://content/<包名>/`（安卓 = 应用数据目录的 `content/`；桌面 = 用户数据目录），或在 `user://settings.json` 的 `"mods"` 数组里写包名；与本地导入的落位相同。
