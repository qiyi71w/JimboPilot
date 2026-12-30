# 开发与实机验证

`JimboPilot/main.lua` 是 Steamodded 入口。界面和其他调用方共享 `JimboPilot.speed`：

- `current()` 读当前倍率；`override` 为 `nil` 表示使用游戏设置，数值表示显式档位。`pending` 为 `nil`、`1`、`4` 或 `"native"`。
- `request(1)`、`request(4)` 和 `restore()` 返回是否接受请求。接受不表示已生效。改选替换待生效值；交还时直接调用 `restore()`，即使正在等待。没有需要调用方另行清理的变速定时器。
- 游戏保存进度和保存选项都引用同一个设置表。Lovely 补丁只让计时读取临时值，不改选项和存档。调整游戏或加载器版本后，要重新检查计时读取点、常驻背景事件、控件和观察器里的源码位置。

## 手动建议边界

`JimboPilot.guidance.setSource(provider)` 接受一个本地函数 `provider(view, reply)`，传 `nil` 断开。正常启动没有来源。函数应当立即返回；可以保留 `reply`，稍后在游戏线程内交回结果。不要向来源传入游戏对象、种子、内部 ID、锁或未来商品。当前局面按公开区域分组，数组顺序就是桌面顺序；`unknown` 表示尚未揭示。

`blindProgress` 对应“比赛信息”中当前底注的公开盲注状态，继续游戏后也能读取。`historyScope='observed'` 表示 `history` 只列本次进入后实际观察到的阶段、盲注、底注与回合。缺少的历史是未知的。例如，继续游戏时小盲注正在进行，能读取 `Small='Current'`，但不能把之前选择盲注的过程写成本次观察记录。

每次调用的 `reply` 只对应这一次请求。结果的 `protocol=1` 标识客户端动作格式，与模型输入版本独立；`revision` 为从 1 开始递增的正整数。`action` 省略表示暂无建议。当前可显示的动作为 `{kind='select' 或 'skip', blind='Small'、'Big' 或 'Boss'}`，必须匹配局面中的 `blind` 和 `actions`。其他阶段会发送可见局面，但还不能显示对应动作。

`reply` 返回是否收下结果，不代表游戏已接受操作。`guidance.target()` 复核就绪和身份，仅返回可画框的当前按钮；等待或失效时返回 `nil`。`analyze()` 丢弃旧请求，下次就绪后重读。`toggle()` 改变启停状态；关闭时取消切档并请求恢复，`speed.request(1)` 与 `speed.request(4)` 均拒绝。建议、真实目标和玩家授权是不同的概念，建议源不能派发动作。

## 隔离客户端

只在独立测试环境运行。需要 Linux x64、Python 3.11+、Xvfb、xauth、xdotool、ImageMagick 的 `import`、[匹配版本](features/speed.md)的游戏归档和加载器。`GAME` 指向只读游戏归档，`CACHE` 包含 `squashfs-root/bin/love`、`squashfs-root/lib/`、`liblovely.so` 和 `smods/`。`RUNS` 指向仓库外的专用绝对路径。不要把 `tests/client` 装入玩家目录。

```sh
run() { python3 tests/launch.py --game "$GAME" --cache "$CACHE" --runs "$RUNS" "$@"; }
run M-R-24 L-R-24 M-R-24 L-R-24
# 将下列变量设为输出的运行目录名（不含路径）。先比较两次原生轨迹。
python3 tests/compare.py "$RUNS/$M_R1" "$RUNS/$M_R2"
python3 tests/compare.py "$RUNS/$L_R1" "$RUNS/$L_R2"
run M-1-24 L-1-24 M-1-24 L-1-24 M-4-24 L-4-24 M-4-24 L-4-24
python3 tests/compare.py "$RUNS/$M_R1" "$RUNS/$M_1A" "$RUNS/$M_1B" "$RUNS/$M_4A" "$RUNS/$M_4B"
python3 tests/compare.py "$RUNS/$L_R1" "$RUNS/$L_1A" "$RUNS/$L_1B" "$RUNS/$L_4A" "$RUNS/$L_4B"
```

每次启动新建 HOME、XDG 目录和私有显示。`R` 只载入加载器和外部观察驱动；其他档位通过真实窗口点击调速。驱动固定种子、起点和牌桌操作，走游戏回调和牌区重排。M 在第八底注设置压力局面，20 步至胜利；L 连跳两盲，7 步至失败。将命令中的 24 改成 12，使用新运行名独立复测。避免同时跑其他重负载任务。

`evidence/` 下的 `trial.json` 记录参数与负载，`timing` 记录时钟、帧、请求与生效，`trace` 记录规则轨迹，`visual` 单列已确认的表现事件。隐藏随机诊断仅供隔离离线比较。`result` 为 `ok` 仅表示走完路线，还需比较器退出 0。遇到首差保留两份原始轨迹；原生自身不一致时不判等。只对完整一致的样本，取从提交到下一就绪的实秒总和，以两条路线首个 R 之和除以各自两次 4× 的均值之和。

## 手动指引实机对照

```sh
run B-G-24 B-P-24 B-S-24
run B-N-24 B-U-24 B-C-24 B-D-24
# C_RUN 取上一次 B-C-24 输出的目录名。
run --restart "$RUNS/$C_RUN/.local/share/love/Balatro/settings.jkr" B-O-24
run B-V-24 B-L-24
```

`B` 使用独立观察驱动 `tests/client/blind.lua`。以普通新局为起点，1280×720，在窗口中点击或按键。`evidence/timing` 记录请求、回包、窗口命中和实际状态，`request*.json` 是来源收到的局面，`window*-before.png`、`window*-after.png` 是输入前后画面。另查该运行的 `.local/share/love/Balatro/` 下命名截图。逐次检查 `result` 为 `ok`，并核对截图上金框与可选按钮一致，等待、失效或关闭后不残留。

- G：替换隐藏牌序、种子、内部随机字段和未展示商品，点重新分析，比对完整输入。首包序号 0 应报格式错误，重新分析后序号 1 可用。注入不兼容、非法、逆序和重复结果，临时加锁，改动按钮造成歧义或缺失；最后在格式错误状态手选小盲注。
- P：打开和关闭菜单，长按 R 同种子重开，选盲、回主菜单、切换两次档案、继续同牌面，遇到解锁提示由窗口点继续。对照 `public-blinds.png` 与请求中的 `blindProgress`。旧回包不得影响重新建立的请求。
- S：起始资金与高牌等级提高。翻面、替换背面点数、揭示、同牌离区重入，手选出牌、收款、刷新商店、离开，检查每次新局面和迟到结果。
- N 不接来源；U 启用额外规则。C 在 4× 时关闭，再手选盲注；O 复制 C 的游戏设置和独立开关后重启，检查仍关闭并从窗口重新开启。
- D：在面板上按下，移到手牌上松开，检查牌桌没有收到释放。手选并弃五张后，在补牌中连续点击 4× 和关闭。为命中短窗口，期间只由客户端采集 `pending.png`。检查同帧按下并松开关闭按钮时 4× 仍待生效，恢复操作后仍为原版 2×，下一次手选牌恰好收到一次释放。
- V、L 固定两个跳过标签，分别使用第八底注高等级高牌与必须出五张的 Boss 起点。玩家连跳两盲，在唯一选择处等待，亲自选盲、出牌到胜负浮层。

## 定向检查

```sh
run --seed JPALT24 T-R-24 T-R-24
# 两次同种子 T 原生比较一致后，再与以下两次逐一比较。
run --seed JPALT24 T-1-24 T-4-24
run W-W-24 M-Q-24 X-R-24 X-R-24 X-X-24
run U-U-24
run M-E-24
run M-V-24
run --restart "$RUNS/$X_RUN/.local/share/love/Balatro/settings.jkr" X-X-24
```

- U：仅在本次隔离副本中加入 `tests/extra`，让每轮出牌次数增至 5，验证额外规则启用时拒绝 1× 与 4×，查看隔离档案内的 `unsupported.png`。观察驱动放在测试 HOME 下的 `probe/`，由独立 Steamodded 副本在加载结束后挂载，不登记为规则模组。
- T：换种子、补牌时制造长帧、额外延迟回调。保持驱动版本一致，比较器会保留回调源码位置。
- W：普通新局，窗口选择盲注、选牌、弃牌、补牌中改速、恢复。检查 `evidence/window*.png` 和隔离档案内的 `pending.png`。
- Q：原值 2×，以 4× 进入回合结算，登记恢复，等收款可用后交还。与 M 原生轨迹比较。
- E：胜利已确定但结果浮层尚未打开时，用游戏的 Escape 回调打开和退出普通菜单。检查 `timing` 中暂停、恢复仍为 4×，实际胜利后才恢复原速。
- V：比较器负对照。第 8 步仅在查询可用目标期间禁用第一张兑换券，余额、价格和库存保持不变。对比同版 M 原生轨迹应退出 1，首差是 `boundary|8|cash` 少了 `redeem1`。其他可用性按区域和槽位与对应 `area`、`card` 身份记录一起核对；出牌、弃牌可选择与当前能否提交分开记录。
- X：原值 2×，窗口切档与恢复；在补牌和计分中登记、取消，检查非法请求。重开后再带着覆盖保存并退出。`X_RUN` 选择该次隔离运行名。重启复查原值；重开全轨迹和设置恢复分别判断。
