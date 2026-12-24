# 种子求解器 Seed Route

Balatro（小丑牌）模组。它读取当前牌局的种子，算出之后的发牌、商店和补充包，帮你找出能赢的打法。

A Balatro mod that reads the seed and solves the current blind or the whole run. The interface is in Chinese.

## 功能

- **回合内求解**：在盲注里找出能过关、而且收益尽量高的打法。
- **整局求解**：从现在的局面一直求到第 8 底注的 Boss，出牌、买卖、开包和选盲都包括在内。
- **自动打牌**：按求出的路线替你打，可以随时暂停和继续。
- **执行一步**：只替你打路线的下一步，然后停下。
- **撤销**：退回到上一次发完牌、进商店、刷新、开包或选盲时的局面，可以连续撤销。

## 安装

需要 Windows 和 Steam 版 Balatro 1.0.1o。请装下面写明的版本，别的版本可能用不了，也可能算不准。

1. 安装 [Lovely 0.9.0](https://github.com/ethangreen-dev/lovely-injector/releases/tag/v0.9.0)：下载 `lovely-x86_64-pc-windows-msvc.zip`，把里面的 `version.dll` 放进 Balatro 的安装目录（在 Steam 里右键点游戏，选“管理”→“浏览本地文件”就能打开）。
2. 安装 [Steamodded 26.1002.0](https://github.com/Steamodded/smods/releases/tag/26.1002.0)：下载 Source code (zip)，解压到 `%APPDATA%\Balatro\Mods`。没有 `Mods` 文件夹就新建一个。
3. 把 [SeedRoute-0.11.1.zip](https://github.com/Zeno37/SeedRoute/releases) 也解压到 `%APPDATA%\Balatro\Mods`。
4. 完全退出游戏再启动。进入牌局以后，屏幕右上角会出现“种子求解器”。

解压以后，`Mods\smods-26.1002.0` 和 `Mods\SeedRoute` 里面应该直接就是模组的文件，不要多套一层文件夹。

## 怎么用

1. 点右上角的“种子求解器”打开面板，选“回合内求解”或“整局求解”。回合内求解要在盲注里、发完牌以后才能用；整局求解在选盲、出牌、商店和卡包界面都能用。
2. 点“开始求解”。
3. 有了路线以后，点“看上一步”“看下一步”翻看，照着打；也可以点“自动打牌”或“执行一步”让它替你打。

自动打牌和执行一步会在你的牌局里真的出牌、花钱和卖牌，游戏会照常存档。

### 回合内求解的目标

| 目标 | 最先追求 |
| --- | --- |
| 金钱优先 | 过关后手里的钱 |
| 等级优先 | 牌型升级和星球牌 |
| 塔罗优先 | 塔罗牌和幻灵牌 |
| 成长优先 | 小丑身上永久增长的倍率和筹码 |
| 均衡 | 各种收益都折算成钱，总价值最高 |
| 自定义 | 和均衡一样，每种收益值多少钱由你定 |

面板会按你的小丑和牌组显示能调的选项，例如想要哪种星球牌、哪些牌可以删、哪些小丑可以卖。用不上的不会显示。

### 小提示

- 求解线程越多越快，处理器核心够多的话，建议在面板上调到 8 至 16 个。
- 回合内求解不会用塔罗、星球和幻灵牌。想用的话，可以用“执行一步”打到想用牌的时候，自己用掉，再点“重新求解”。
- 整局求解不保证每个种子都能找到路线。5 分钟没找到会暂停，可以点“接着找”。
- 只支持原版内容的单人普通对局。牌局里有其他模组加的小丑或卡牌时，可能求不了，也可能算不准。
- 不要删除 `Mods\lovely` 文件夹，求解器要用到它。

更新记录见 [CHANGELOG.md](CHANGELOG.md)。

## 许可证

Copyright (C) 2026 Zeno37，以 [GPL-3.0](LICENSE) 许可证发布。`fastcalc.lua` 的部分函数改写自游戏和 [Steamodded](https://github.com/Steamodded/smods)（GPL-3.0），修改于 2026 年。
