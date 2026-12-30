# JimboPilot

JimboPilot 是 Balatro（小丑牌）的游戏内 AI 助手。目标是在牌桌上标出建议的操作，你可以照着打，也可以让它代打。

> **开发中，暂时没有可下载的版本。** 想收到发布通知，可以点右上角的 Watch → Custom → Releases。

## 试用开发版

普通对局中已能手动调速、关闭和重新开启助手。开发版还没有接入 AI，正常启动会显示“未连接建议源”，所有操作由玩家完成。

连接建议源后，助手可以标出选盲按钮、要选的手牌和需要取消的误选。收到出牌或弃牌建议后，可以在完整面板点 **单步** 执行这一手。直接操作牌桌即可接管，按 **F10** 可立即停止。游戏已经接受的操作仍会结算。

在已有 Lovely 和 Steamodded 的[兼容环境](docs/features/speed.md)中，把仓库的 `JimboPilot/` 目录复制到 `Mods/` 下，确认目录内有 `JimboPilot.json` 和 `lovely.toml`。只安装这个目录。重启游戏，进入普通对局，点右侧面板的 **展开**，选择 **4×**。点 **恢复原版** 即可回到自己的速度。

## 计划中的功能

- **画框指引**：扩展到小丑牌、商店和消耗牌等操作，并标明先后顺序。
- **单步执行**：支持更多类型的动作，下一步仍由你决定。
- **全自动模式**：让助手连续打完整局。

助手只依据你当时能看到的信息给建议，不使用牌堆顺序、未来的商店商品和本局种子。

## AI 来自哪里

建议将由 [JimboMind](https://github.com/qiyi71w/JimboMind) 给出，它是一个从零自学的 Balatro 金注 AI。发布时，模型和运行环境会一起打包，在你的电脑上用 CPU 就能运行。

## 进度

- [ ] 游戏内指引、单步执行和随时接管（进行中）
- [ ] 接入 JimboMind，加入全自动模式
- [ ] 安装包和使用文档

模组基于 [Lovely](https://github.com/ethangreen-dev/lovely-injector) 和 [Steamodded](https://github.com/Steamodded/smods)，目前针对 Balatro 1.0.1o 开发，先支持普通模式。

## 文档

- [面板、显示字段和快捷键](docs/features/panel.md)
- [手动模式、选盲与手牌指引](docs/features/guidance.md)
- [单步执行、暂停和接管](docs/features/step.md)
- [调速、等待状态与适用范围](docs/features/speed.md)
- [开发与隔离客户端验证](docs/development.md)

## 许可

[MIT](https://github.com/qiyi71w/JimboPilot/blob/main/LICENSE)。运行游戏需要自备合法的 Balatro 副本和加载器。
