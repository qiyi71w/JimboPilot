# JimboPilot

Balatro（小丑牌）的游戏内 AI 助手。它在牌桌上标出建议的操作，你可以照着打，也可以让它代打。

> **开发中，暂时没有可下载的版本。** 想收到发布通知，可以点右上角的 Watch → Custom → Releases。

## 试用开发版

开发版已经接入 JimboMind。在普通对局里，每到需要你决定的时候，面板都会显示它的建议。推演时间可以选快速、均衡或深度，见[推演策略](docs/features/guidance.md#推演策略)。8 种难度都能用，金注以外标为“实验性”。[推理包](docs/features/guidance.md#推理包)还没有公开发布；没有推理包时，可以照常手动游戏和调速。

助手能指引选盲、跳盲、重掷 Boss 盲注、移牌、出牌、弃牌、收款、逛商店、使用消耗牌和开包选牌。选错牌时，红框会标出需要取消的选择。

在完整面板点 **单步** 或按 **F9**，助手只执行当前建议。例如，买下卡包后，要等看见包里的牌再决定选哪张。按 **F6** 开启[全自动](docs/features/auto.md)，助手会一直打到本局结束；想一局接一局地打，用[持续运行](docs/features/continuous.md)。直接操作牌桌即可接管，按 **F10** 可立即停止。游戏已经接受的操作仍会结算。

在已有 Lovely 和 Steamodded 的[兼容环境](docs/features/speed.md)中，先[构建管道辅助库](docs/development.md#管道辅助库)，再把仓库的 `JimboPilot/` 目录复制到 `Mods/` 下，确认目录内有 `JimboPilot.json` 和 `lovely.toml`。只安装这个目录。重启游戏，进入普通对局，点右侧面板的 **展开**，选择 **4×** 即可加速，点 **恢复原版** 回到自己的速度。Windows 和 Linux 都可以调速。

助手只根据你当时能看到的信息给建议，不使用牌堆顺序、未来的商店商品和本局种子。种子只记在本机的[战绩](docs/features/results.md)里，不会发给推理包。

## AI 来自哪里

建议由 [JimboMind](https://github.com/qiyi71w/JimboMind) 给出，它是一个从零自学的 Balatro 金注 AI。发布时，模型和运行环境会一起打包，在你的电脑上用 CPU 就能运行。

## 进度

- [x] 游戏内指引、单步执行和随时接管
- [x] 显示 JimboMind 的即时建议和推演结果
- [x] 全自动打完一局
- [x] 记录每局战绩
- [x] 一局接一局地打
- [ ] 安装包和使用文档

模组基于 [Lovely](https://github.com/ethangreen-dev/lovely-injector) 和 [Steamodded](https://github.com/Steamodded/smods)，目前针对 Balatro 1.0.1o 开发，先支持普通模式。

## 文档

- [面板、显示字段和快捷键](docs/features/panel.md)
- [战绩、筛选和逐局明细](docs/features/results.md)
- [手动模式、选盲与手牌指引](docs/features/guidance.md)
- [重排手牌和小丑牌](docs/features/reorder.md)
- [商店买卖、重掷和离店](docs/features/shop.md)
- [使用库存消耗牌](docs/features/consumables.md)
- [开包、选牌和跳过](docs/features/packs.md)
- [单步执行、暂停和接管](docs/features/step.md)
- [全自动打完一局](docs/features/auto.md)
- [持续运行：一局接一局地打](docs/features/continuous.md)
- [调速、等待状态与适用范围](docs/features/speed.md)
- [架构、推理包与进程管理](docs/architecture.md)
- [开发与隔离客户端验证](docs/development.md)

## 许可

[MIT](LICENSE)。运行游戏需要自备合法的 Balatro 副本和加载器。
