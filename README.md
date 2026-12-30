# JimboPilot

Balatro（小丑牌）的游戏内 AI 助手。它在牌桌上标出建议的操作，你可以照着打，也可以让它代打。

> **开发中，暂时没有可下载的版本。** 想收到发布通知，可以点右上角的 Watch → Custom → Releases。

## 计划中的功能

- **画框指引**：框出该选的手牌、小丑牌和该按的按钮，并标明先后顺序。
- **单步执行**：让助手完成当前这一个动作，下一步仍由你决定。
- **全自动模式**：让助手连续打完整局。
- **随时接管**：你一操作游戏或按下紧急停止，助手就停手。游戏已经接受的操作无法撤销。

助手只根据你当时能看到的信息给建议，不读取牌堆顺序、未来的商店商品和本局种子。

## AI 来自哪里

建议由 [JimboMind](https://github.com/qiyi71w/JimboMind) 给出，它是一个从零自学的 Balatro 金注 AI。发布时，模型和运行环境会一起打包，在你的电脑上用 CPU 就能运行。

## 进度

- [ ] 游戏内指引、单步执行和随时接管（进行中）
- [ ] 接入 JimboMind，加入全自动模式
- [ ] 安装包和使用文档

模组基于 [Lovely](https://github.com/ethangreen-dev/lovely-injector) 和 [Steamodded](https://github.com/Steamodded/smods)，目前针对 Balatro 1.0.1o 开发，先支持普通模式。

## 许可

[MIT](LICENSE)
