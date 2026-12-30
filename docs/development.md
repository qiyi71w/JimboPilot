# 开发与实机验证

`JimboPilot/main.lua` 是 Steamodded 入口。界面和其他调用方共享 `JimboPilot.speed`：

- `current()` 读当前倍率；`override` 为 `nil` 表示使用游戏设置，数值表示显式档位。`pending` 为 `nil`、`1`、`4` 或 `"native"`。
- `request(1)`、`request(4)` 和 `restore()` 返回是否接受请求。接受不表示已生效。改选替换待生效值；交还时直接调用 `restore()`，即使正在等待。没有需要调用方另行清理的变速定时器。
- 游戏保存进度和保存选项都引用同一个设置表。Lovely 补丁只让计时读取临时值，不改选项和存档。调整游戏或加载器版本后，要重新检查计时读取点、常驻背景事件、控件和观察器里的源码位置。

## 手动建议边界

`JimboPilot.guidance.setSource(provider)` 接受一个本地函数 `provider(view, reply)`，传 `nil` 断开。正常启动没有来源。函数应当立即返回；可以保留 `reply`，稍后在游戏线程内交回结果。不要向来源传入游戏对象、种子、内部 ID、锁或未来商品。当前局面按公开区域分组，数组顺序就是桌面顺序；`unknown` 表示尚未揭示。

`blindProgress` 对应“比赛信息”中当前底注的公开盲注状态，继续游戏后也能读取。`historyScope='observed'` 表示 `history` 只列本次进入后实际观察到的阶段、盲注、底注与回合。缺少的历史是未知的。例如，继续游戏时小盲注正在进行，能读取 `Small='Current'`，但不能把之前选择盲注的过程写成本次观察记录。

每次调用的 `reply` 只对应这一次请求。结果的 `protocol=1` 标识客户端动作格式，与模型输入版本独立；`revision` 为从 1 开始递增的正整数。`action` 省略表示暂无建议。其他阶段会发送可见局面；以下动作可以显示指引：

- 选盲：`{kind='select' 或 'skip', blind='Small'、'Big' 或 'Boss'}`，必须匹配局面中的 `blind` 和 `actions`。
- 手牌：例如 `{kind='discard', cards={2,4}}`。`play`、`discard` 必须出现在 `actions` 中。`cards` 是本次请求 `areas.hand.cards` 中从 1 起算的下标，至少一个，不能重复，张数上限分别见 `playLimit`、`discardLimit`。`forced` 表示必须保留的选择。`submissions` 只记录实际观察到的出牌和弃牌，按提交顺序列出动作、回合和公开牌面。背面弃牌保持未知，背面出牌只有在出牌区实际翻开后才补上牌面。

每份手牌请求都从当前对局读取 `activeBlind.key` 和 `activeBlind.disabled`，分别表示公开的盲注规则和该规则是否已停用。继续游戏时也能读取，不能仅从 `blind='Boss'` 或上次选盲推断。规则或停用状态变化会使原建议失效。`actions` 表示可操作性，能出牌不保证该手能计分。

同一请求内，尚未开始操作时较新结果可替换当前建议。选牌和换位会锁定建议；换位只改变显示位置。目标离区后即使回到原位也需要新请求。`guidance.plan()` 每次按实况复核，失效时不返回动作。调用方只读，当场检查是否仍是同一张动作表且 `ready` 为真。手牌的 `targets` 是绑定对象，`marks` 按对象给出 `pick`、`selected` 或 `cancel`。先处理 `cancel`，再处理 `pick`，两者都没有且提交可用时 `node` 才是当前确认按钮。`elapsed` 是从请求到收下结果的实际秒数；`toggleMarkers()` 只控制牌桌标记。

`reply` 返回是否收下结果，不代表游戏已接受操作。`guidance.target()` 复核就绪和身份，仅返回可画框的当前按钮；等待或失效时返回 `nil`。`analyze()` 丢弃旧请求，下次就绪后重读。`toggle()` 改变启停状态；关闭时取消切档并请求恢复，`speed.request(1)` 与 `speed.request(4)` 均拒绝。建议、真实目标和玩家授权是不同的概念，建议源不能派发动作。

选盲按钮暂时被锁时，`plan()` 和 `target()` 都返回 `nil`，面板仍可读 `waitingLabel()` 的动作名与本次请求的 `elapsed`。文字只用于显示；解锁后必须重新检查当前目标。

### 决策详情

`reply` 的结果可带 `details`。`score` 是评分，`simulations` 是非负整数推演次数，`seconds` 是非负推演秒数，`change` 说明建议变化。`candidates` 按来源顺序列出 `{name=名称, score=可选评分}`。数值须有限，名称与变化说明须为非空单行 UTF-8 文本，最多 256 字节。无效字段跳过；无名称的候选不显示。只传玩家可见的内容，不把评分解释为胜率。

当前动作收下的展示值不随来源后续改写而变化。重新分析或换动作不会沿用旧详情。面板的“耗时”来自客户端实际等待，和来源提供的“推演耗时”分开。弃牌只提示选牌进度与下一步，不接收额外说明。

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

### 手牌指引

```sh
run B-H-24 B-HF-24
run B-HT-24 B-HV-24
run B-HB-24
```

这些用例沿用 B 的窗口入口，选盲后由 `tests/client/hand.lua` 向当前请求交回受控结果。所有选牌、换位和提交都通过窗口完成。检查 `timing` 中的操作顺序、目标和提交后效，并核对命名截图与同次的 `request*.json`：

- H：即时出牌建议更新为弃牌，旧版本与开始操作后的更新被拒绝。部分、误选、多选、隐藏、纠正、重新分析后提交一次；核对 `wrong.png`、`corrected.png` 和下一手公开历史。
- HF：空结果、重复目标、超限、五张目标。四张时没有确认框，五张时分别禁用点击、限制一次点击、隐藏按钮、锁定输入和暂时清空回调，恢复后原建议仍可用。摘除确认按钮、改错回调、增加同名目标或替换节点后，即使恢复原按钮也必须重新分析。最后手动出牌；把剩余弃牌设为零，旧请求和新弃牌建议都应被拒绝。
- HB：连跳两盲，进入要求五张牌才能计分的 Boss。返回菜单切换档案后继续，确认新请求含 `bl_psychic`，手出一张，检查少一手且零分。随后在隔离局面换成同分数要求的 `bl_eye` 再停用它，两次均应拒绝旧回包并发送更新后的规则。
- HT：将第二张牌设成与第一张相同的牌面，拖动交换，分别选择替代物和原对象。将当前目标移出后放回原位，输入内容相同，原回包仍应失效。
- HV：翻面后改变隐藏牌面，再翻开确认公开输入变化。手动弃掉背面牌，改变弃牌区该牌的点数，完整输入应保持一致。手动打出背面牌，在出牌区实际翻开后核对历史。

### 面板和窗口输入

```sh
run B-A-24 B-I-24 B-F-24
# I_RUN 为上一步 B-I-24 输出的隔离目录名。
run --restart "$RUNS/$I_RUN/.local/share/love/Balatro/settings.jkr" B-IR-24
```

- A：核对 `details`、`candidates` 的分页、长名称、评分和无效字段，下一版弃牌建议在 `revised` 不再显示旧候选。检查 `partial`、`wrong`、`ready` 和 `reanalyzed`。将指针悬停在牌上，点击空白，面板内右键、调速、拖过手牌、隐藏与呼出。`timing` 的 `blank room` 和 `panel isolated` 应指向同一次原生按下，已选两张不变，牌桌右键再正常清除选择。
- F：另需 `xwininfo`。在标题上按下鼠标，分别打开游戏菜单和将焦点移到私有显示的根窗口，松开后返回。检查 `menu-returned`、`blur-returned` 和 `timing`，面板手势不传入牌桌；两次恢复后的下一次手选各产生一次按下、释放和选牌。
- 另跑 `B-G-24`，对照 `locked`、`locked-compact` 和两张 `revalidated` 截图。等待时保留同一动作和耗时，移除金框；解锁后重新指向原按钮，歧义或失效时清掉建议。
- I：第八底注，五张小丑牌、两张消耗牌和五张出牌目标。对照 `inventory`、`consumable` 与移走面板后的 `uncovered`。分别隐藏精简计时和完整战绩，滚轮放大至 110%，拖至右下角锁定，尝试移动及缩放。在 1280×720、1024×768、1600×900 间切换，检查 `locked`、`narrow`、`hidden-narrow`、`restored-narrow`、`large`、`returned`。
- IR：仅复制游戏设置和独立偏好。核对 `restart`、`restart-narrow`、`restart-full` 的位置、锁、大小与两组字段。点隐藏指引和复位，检查 `reset` 位置、100% 和解锁状态，再显示指引、收起并手选盲注。不能恢复上次的目标。

## 单步、暂停与调速联验

先跑[单步出牌和弃牌](features/step.md#隔离验证)的手动、单步和接管对照。再用下方定向检查中 `X-X-24` 保存的原版 2× 设置启动 `J`。用 `--restart` 时，以 `timing` 的 `runtime` 行中游戏实际读到的倍率为准，`trial.json` 中的 `native` 是新建档案的默认值。用例名末尾是面板选择的倍率和帧率上限。`Restart` 则只检查原值，不选档。

```sh
joint() { run --restart "$RUNS/$X_RUN/.local/share/love/Balatro/settings.jkr" "$@"; }
joint J-Panel1-24 J-Panel4-24 J-Interrupt4-24 J-Isolate4-24
joint J-Mixed1-24 J-Mixed4-24 J-Switch1-24
# SWITCH_RUN 取刚才 J-Switch1-24 的目录名。
run --restart "$RUNS/$SWITCH_RUN/.local/share/love/Balatro/settings.jkr" B-O-24
joint J-Pause4-24 J-Reenter4-24 J-Quit4-24
# QUIT_RUN 取刚才 J-Quit4-24 的目录名。
run --restart "$RUNS/$QUIT_RUN/.local/share/love/Balatro/settings.jkr" J-Restart4-24
for sample in 1-24 4-24 4-12; do
    for repeat in 1 2; do
        joint J-Button"$sample" J-Draw"$sample" J-DrawTake"$sample" J-ScoreTake"$sample"
    done
done
for rate in 1 4; do
    joint J-Clock"$rate"-24 J-Score"$rate"-24 J-Cash"$rate"-24
    joint J-DrawCut"$rate"-24 J-ScoreCut"$rate"-24 J-CashCut"$rate"-24 J-CashTake"$rate"-24
done
```

`tests/client/joint.lua` 只挂载在测试副本。每次检查 `evidence/result`、`timing`、`request*.json` 和隔离档案内的截图。输入来自窗口，短按组合由客户端调用私有显示上的 `xdotool`，同帧与否看实际收到的帧号。`release` 是内部重放过期任务，应始终被挡。记录中的 `initial` 到 `final` 可用于计算实际帧率。

- `Panel`：同帧单步和停止，两种先后都不得派发；再让面板和牌桌按两种顺序接收点击，牌桌各选中一次。`Isolate`：误选、悬停、空白、改速、拖过手牌、面板左右键，最后确认原授权只提交一次。
- `Mixed`：点手牌后把光标移到可用的出牌按钮，同帧穿插面板点击。正反序与拖动都不能意外出牌。原版每次更新只处理一对左键手势，两个牌桌点击夹面板时保留第一对，下一帧不补点。接管后再点倍率应保留新选择，反过来则恢复原值。`Switch`：同帧连点关闭或开启两次，检查仅明确开启才有新请求。最后保持关闭，用 `B-O` 从隔离设置重启并手动开启。
- `Interrupt`：无源、执行中和等待未回包时隐藏面板按 F10；在面板关闭、重开及来源断开、恢复后检查旧任务。`Pause`：菜单中 F8 关闭或 F10 停止，比赛信息弹窗中由夹具改变选择，另测菜单和失焦返回后原授权继续。`Reenter` 从主菜单继续，比较两份请求的公开手牌。`Quit` 在授权后退出；`Restart` 以同种子重启，仍需玩家授权。
- `Button`：零间隔选牌后确认按钮尚不可用，下一帧复核后才提交。`Draw`：补牌中登记另一档，等下一手才生效。重放旧任务不提交，再点单步才可出牌。`Score` 在途失焦后返回，计分中改速。`Cash` 用升级高牌的起点，等收款可用才换档。`Cut` 用 F10，`Take` 用牌桌右键接管（收款场景增加一张小丑牌），只在安全时恢复 2×。核对旧任务到期、资源和下一次手选或收款。
- `Clock`：观察器设置本次任务到期时间，分别等待 0.5、5 和 0 秒。核对 `due delta` 和独立 250 毫秒截止点的 `deadline`，以单调实秒计算。这是计时夹具，不测推理耗时。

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
