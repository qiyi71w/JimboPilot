# 开发与实机验证

`JimboPilot/main.lua` 是 Steamodded 入口。各模块的职责、推理包和进程管理见[架构](architecture.md)。界面和其他调用方共享 `JimboPilot.speed`：

- `current()` 读当前倍率；`override` 为 `nil` 表示使用游戏设置，数值表示显式档位。`pending` 为 `nil`、`1`、`4` 或 `"native"`。
- `request(1)`、`request(4)` 和 `restore()` 返回是否接受请求。接受不表示已生效。改选替换待生效值；交还时直接调用 `restore()`，即使正在等待。没有需要调用方另行清理的变速定时器。
- 游戏保存进度和保存选项都引用同一个设置表。Lovely 补丁只让计时读取临时值，不改选项和存档。调整游戏或加载器版本后，要重新检查计时读取点、常驻背景事件、控件和观察器里的源码位置。

## 手动建议边界

`JimboPilot.guidance.setSource(provider, status, followed)` 接受一个本地函数 `provider(view, reply)`，传 `nil` 断开。正常启动时来源是推理包，即 `setSource(JimboPilot.advice.request, JimboPilot.service.text, JimboPilot.advice.follow)`；换成别的来源后，推理包的故障和答复不影响它。`status` 可以省略。它在来源不能接受询问时返回原因和下一步，面板照此显示，其余时候返回 `nil`。`followed` 也可以省略，它在建议仍然有效、但页面因移牌而更新时调用，不要求新的答复。`guidance.withdraw(provider)` 只在该来源仍在使用时作废它的建议和授权。`provider` 应当立即返回；可以保留 `reply`，稍后在游戏线程内交回结果。`view` 是一张 `visible-v2` 公开页面，见[公开页面](#公开页面)。

每次调用的 `reply` 只对应这一次请求。结果的 `protocol=1` 标识客户端动作格式，与页面版本独立；`revision` 为从 1 开始递增的正整数。收到答复后，只改变选牌不会再次请求。`action` 省略表示暂无建议。带 `refused='原因'` 的结果没有 `action`，表示当前局面没有建议。即使玩家已经授权单步，它也会撤销同一请求先前的建议。

页面不列出可选动作，`reply` 按实况核对，做不到的动作返回 `false`，并在面板说明原因。除下方两个示例外，另见[跳盲与收款](#选盲跳盲与回合收款)、[重排](#手牌和小丑牌重排)、[商店交易](#商店单步验证)、[库存消耗牌](#库存消耗牌)和[卡包](#卡包)。

- 选盲：`{kind='select' 或 'skip', blind='Small'、'Big' 或 'Boss'}`，`blind` 必须与页面的 `blind_on_deck` 相同。
- 手牌：例如 `{kind='discard', cards={2,4}}`。`cards` 是页面 `hand` 中从 1 起算的下标，至少一个，不能重复，最多 5 张。`forced_selection` 为真的牌必须包含在内。能出牌不保证该手能计分。

除重排以外的动作可以带 `moves`，要求先移牌再执行，例如：

```lua
{kind='play', cards={1,4,8}, moves={{area='jokers',card=3,to=1}, {area='hand',card=1,to=5}}}
```

`moves` 的格式见[重排](#手牌和小丑牌重排)。动作里的 `cards`、`slot` 和 `item` 都是请求发出时的下标，不随移动改变。移动期间 `plan().moves` 是当前这一步，全部落位后 `plan().moves.done` 为真，其余字段与没有 `moves` 时相同。

同一请求内，尚未开始操作时较新结果可替换当前建议。选牌和换位会锁定建议；换位只改变显示位置。目标离区后即使回到原位也需要新请求。`guidance.plan()` 每次按实况复核，失效时不返回动作。调用方只读，当场检查是否仍是同一张动作表且 `ready` 为真。手牌的 `targets` 是绑定对象，`marks` 按对象给出 `pick`、`selected` 或 `cancel`。先处理 `cancel`，再处理 `pick`，两者都没有且提交可用时 `node` 才是当前确认按钮。`elapsed` 是从请求到收下结果的实际秒数；`toggleMarkers()` 只控制牌桌标记。

结果可以带 `more`，表示来源还可能改变这条建议：`'open'` 是还没有定，`'rollout'` 是正在推演。来源之后用同一个 `reply` 交回新的 `action`，或者交回 `kept=true`，表示动作不变，只更新 `more`、`elapsed` 和 `details`；动作表保持原样，牌桌标记不动。两种结果不带 `more` 就是最终建议。`guidance.more()` 返回当前的值，玩家或授权开始操作后返回 `nil`，此后的结果都不再收下。全自动在它有值时不执行。

`reply` 返回是否收下结果，不代表游戏已接受操作。`guidance.target()` 复核就绪和身份，仅返回箭头可以指着的当前按钮；等待或失效时返回 `nil`。`analyze()` 丢弃旧请求，下次就绪后重读。`toggle()` 改变启停状态；关闭时取消切档并请求恢复，`speed.request(1)` 与 `speed.request(4)` 均拒绝。建议、真实目标和玩家授权是不同的概念，建议源不能派发动作。

选盲、跳盲或收款按钮暂时禁点时，`target()` 返回 `nil`。还没开始操作时，`plan()` 也返回 `nil`，面板可用 `waitingLabel()` 和 `elapsed` 显示动作名称与耗时。开始操作后，`plan()` 可保留原动作，但 `ready=false`、`node=nil`。解锁后仍须复核目标。

### 公开页面

`JimboPilot/page.lua` 从实况生成页面，只写玩家此刻能看到或能从公开信息推出的内容。页面不含过去的操作；需要跨页面的计数由读取页面的一方自己累计。空值写成 `JimboPilot.page.null`，不能当作 `nil` 判断。`JimboPilot.page.encode(view)` 按键名排序输出 JSON，内容相同的页面字节也相同。

- `state` 是决策阶段：`BLIND_SELECT`、`SELECTING_HAND`、`ROUND_EVAL`、`SHOP`，或 `TAROT_PACK`、`PLANET_PACK`、`SPECTRAL_PACK`、`STANDARD_PACK`、`BUFFOON_PACK`。
- `hand`、`jokers`、`consumables`、`shop_jokers`、`shop_vouchers`、`shop_booster`、`pack_cards` 按桌面顺序列牌，不可用的区域为空。动作里的下标对应这些数组；动作的区域名沿用游戏写法，库存消耗牌写作 `consumeables`。
- `highlighted` 是该手牌的选中次序，未选中为 `false`。`pack_choices` 是包内剩余次数，包外为空值。
- `blind` 是当前盲注的名称、分数要求和停用状态。`blind_states`、`blind_choices`、`blind_tags` 对应选盲画面，教程尚未开放标签时，`blind_tags` 的 `Small` 和 `Big` 都是 `null`。
- `shop_vouchers` 列出货架上的全部优惠券。`voucher` 只写本底注固有的那一张，优惠券标签带来的不算；兑换任一张后为空值。

背面牌不能与其他未知牌区分：

- 背面手牌在原位只写 `unknown`、`highlighted` 和 `forced_selection`。牌面与牌堆合在 `unseen.cards`，按内容排序。
- 背面弃掉的牌也并入 `unseen.cards`，张数记在 `unseen.discarded`；看过的弃牌列在 `discard`。
- 背面小丑牌在原位只写 `unknown`，内容放进按内容排序的 `hidden_jokers`。
- 种子、随机状态、内部编号、牌堆次序和“本底注打出过”的标记不写入页面。同面牌因此保持相同；`j_ancient`、`j_castle`、`j_idol`、`j_mail` 指定的牌只在对应小丑牌可见或持有时给出。

游戏没有加锁、没有会改变局面的事件、处于决策阶段、每张牌都翻转完毕，并连续两帧如此，才生成页面。控制器转圈和小丑牌提示抖动不影响判断。

只支持普通模式底注 1～8、每次最多选 5 张和标准商店货位。其他情况不发请求：挑战和无尽模式里没有面板；普通对局改动过这些规则时，面板显示原因。

### 决策详情

`reply` 的结果可带 `details`。`score` 是评分，`simulations` 是非负整数推演次数，`seconds` 是非负推演秒数，`change` 说明建议变化。`candidates` 按来源顺序列出 `{name=名称, score=可选评分}`。数值须有限，名称与变化说明须为非空单行 UTF-8 文本，最多 256 字节。无效字段跳过；无名称的候选不显示。只传玩家可见的内容，不把评分解释为胜率。

当前动作收下的展示值不随来源后续改写而变化。重新分析或换动作不会沿用旧详情。面板的“耗时”来自客户端实际等待，和来源提供的“推演耗时”分开。弃牌不接收额外说明。

## 管道辅助库

需要 Rust 工具链，Windows 用 MSVC 目标。在哪个系统上使用，就用那个系统的 Python 构建：

```sh
python3 pipe/build.py --target-dir "$BUILD"
```

`BUILD` 指向仓库外的目录。脚本把 `libjimbopilot_pipe.so` 或 `jimbopilot_pipe.dll` 放进 `JimboPilot/bin/`，这个目录不提交。从 WSL 构建 Windows 版时，用 Windows 的 `python.exe` 运行同一脚本，用 `--cargo` 指定 `cargo.exe`，两个路径都写成 Windows 形式。隔离客户端会连同 `bin/` 一起复制模组，所以先构建再测试。

## 推理包与假包

测试用正式推理包，异常情形用假包 `tests/packages/fake.py`。假包按 `script.json` 应答，用来制造没有握手、半行、超长行、突然退出、字段不符和迟到消息。`driven` 握手后把收到的消息写进 `heard`，再逐行转发测试驱动追加到 `say` 的内容，遇到 `exit` 就退出。它借用正式包的清单和解释器，不随模组发布。

`PACKAGE` 指向本系统的正式包目录，里面有 `manifest.json`。`install.py` 把正式包或假包装进游戏数据目录。正式包只以链接方式引用，不会被改写。

```sh
python3 tests/packages/install.py --build "$PACKAGE" --data "$DATA"
python3 tests/packages/install.py --build "$PACKAGE" --data "$DATA" --script '["exit", "ready"]'
```

`offline.py` 不启动游戏，在 LuaJIT 里运行模组自己的 `service.lua` 和 `pipe.lua`：

```sh
offline() { part=$1; shift; python3 tests/packages/offline.py "$part" --luajit "$LUAJIT" --json "$CACHE/smods/libs/json/json.lua" --build "$PACKAGE" "$@"; }
offline replay --samples "$SAMPLES" --run "$RUNS/replay"
offline resume --samples "$SAMPLES" --run "$RUNS/resume"
offline messages --samples "$MESSAGES" --run "$RUNS/messages"
offline faults --run "$RUNS/faults"
```

`LUAJIT` 在 Linux 上是客户端的 `libluajit-5.1.so.2`，在 Windows 上是游戏目录的 `lua51.dll`。`SAMPLES` 包含同系统上录下的 `requests.jsonl` 和 `answers.jsonl`。`MESSAGES` 是随推理包交付的消息样例。`--run` 必须是新目录。运行目录里的路径含中文和空格。

- `replay`：同一批请求先直接发给推理包，再经桥接发送。每页的计数和每个动作都必须一致，动作还必须与录下的相同。
- `resume`：先做一遍 `replay`。然后每个页面用自己的计数重新登记一次，再随机选 12 处结束进程、用保存的计数恢复，后续各页的计数必须逐字节相同。最后检查各种登记错误和新页面对旧询问的取代。
- `messages`：逐条发送样例，核对每条应答。不比较耗时、与系统有关的清单字段，以及被打断的推演进行到第几阶段。没有被打断的询问多出一条应答也算失败。
- `faults`：缺少包或辅助库、难度没有列出、清单和握手不符、各种故障、处理顺序、重启上限和手动重试。时钟由脚本拨快，不实际等待 90 秒。

`decode.py` 检查录下的建议能否原样变成动作。它用模组自己的 `advice.lua`、`guidance.lua` 和各决策模块解码，把动作逐步施加到模拟的牌桌，再与建议逐项比较：

```sh
python3 tests/packages/decode.py --luajit "$LUAJIT" --json "$CACHE/smods/libs/json/json.lua" --game "$GAME" --whole "$GAMES"/* --samples "$SAMPLES" --run "$RUNS/decode"
```

`GAMES` 下每个目录是一局的记录。结果给出条数、先移牌的条数和两区都移的条数。重掷 Boss 和背面小丑牌没有录到，由脚本按同样的格式构造。每条先移牌的建议另跑五次：移好第一张又移回去（`undone`）、全部手动移好（`byHand`）、移好后打乱（`scattered`）、单步移好后打乱（`late`），以及列表缺项（`holed`）。前四种在任何时候提交，次序都必须与建议一致。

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

### Windows 客户端

从 WSL 用同一个 `tests/launch.py` 运行 Windows 客户端。它在 WSL 里准备目录，再由 `tests/desktop.py` 用 Windows Python 启动游戏。客户端运行在单独创建的桌面上，输入直接投递到它的窗口，不占用玩家的桌面、鼠标和键盘。

```sh
winrun() { python3 tests/launch.py --game "$WINGAME" --lovely "$LOVELY" --python "$WINPYTHON" --cache "$CACHE" --runs "$WINRUNS" "$@"; }
winrun --build "$WINPACKAGE" P-Step-24
```

`WINGAME` 是含 `Balatro.exe` 和配套 DLL 的只读目录，`LOVELY` 是 Lovely 0.9.0 的 Windows 压缩包，`WINPYTHON` 是 Windows `python.exe` 在 WSL 里的路径。`WINRUNS` 必须在 Windows 磁盘上。`WINPACKAGE` 是 Windows 版推理包，写成 Windows 路径。

- 每次运行复制一份游戏和加载器，并使用自己的 `APPDATA`、`LOCALAPPDATA`、`USERPROFILE` 和 `TEMP`。存档目录名含中文和空格。
- 可以同时运行多个客户端，用 `--jobs` 指定数量，或分别启动多个 `launch.py`。每个客户端有自己的目录、档案、桌面和推理进程，结束时只清理自己启动的进程。
- `evidence/host.log` 记录投递的输入。游戏内截图在 `游戏 数据/Balatro/` 下。Windows 上没有操作前后的整窗截图。
- 倍率对照沿用[隔离客户端](#隔离客户端)的路线和命令，把 `run` 换成 `winrun`，`RUNS` 换成 `WINRUNS`。参照只取 Windows 的原生运行，不与 Linux 轨迹互比。计时时加 `--jobs 1`，不要同时跑其他重负载任务。
- `--restart` 使用的设置在该次运行的 `游戏 数据/Balatro/settings.jkr`。
- 没有显示出来的桌面上，窗口得不到焦点，指针位置也会在每次投递后归零。`tests/client/desktop.lua` 因此固定报告有焦点，并保留最后一次投递的位置。真实鼠标、键盘、失焦和前台窗口切换要在玩家桌面上另行检查，用到失焦的用例不能在这里运行。最小化可以用，窗口状态由游戏自己读取。

## 推理包进程

```sh
run --build "$PACKAGE" P-Live-24 P-Kill-24 P-Quit-24 P-Crash-24 P-Missing-24
run --build "$PACKAGE" P-Silent-24 P-Half-24 P-Long-24 P-Exit-24 P-Step-24
```

`P` 使用 `tests/client/package.lua`，两个平台都能运行。先构建管道辅助库。`evidence/processes*.json` 列出游戏的全部子进程，`evidence/left.json` 是游戏结束后仍在运行的进程，`left` 必须为空。

- Live、Kill 用正式包。主菜单里不应启动进程；进白注局，等待连接，再回主菜单、换成金注局、关闭再开启助手，进程编号不变。Live 正常退出，Kill 由测试工具强制结束游戏。
- Quit、Crash 用假包，它还带一个不读输入的子进程，分别正常退出和强制结束。
- Missing 没有安装包，检查提示后手动选盲。
- Silent 实际等满 90 秒，Half 只发半行。等待期间授权一次单步再按 F10，然后按 F8 关闭助手。`timing` 的 `key` 行记录按键处理前后的状态，`frames` 行记录帧数和最长一帧。
- Long、Exit 连续故障三次后停止。Exit 按 F4 重试并连上。
- Step 由受控建议给出指引，手动选盲，再单步出牌一次。

## 推理包的建议

```sh
run --build "$PACKAGE" --limit 900 A-Walk-24
run --build "$PACKAGE" --limit 900 A-Stakes-24 A-Link-24
run --build "$PACKAGE" A-Step-24 A-Cut-24 A-Sale-24 A-Empty-24 A-Challenge-24 A-Endless-24
run --build "$PACKAGE" A-Refuse-24 A-Order-24 A-Break-24 A-HangPage-24 A-HangAsk-24
run --build "$PACKAGE" A-Move-24 A-Pass-24
```

`A` 使用 `tests/client/advice.lua`，两个平台都能运行。`--limit` 是单个客户端的运行上限，默认 250 秒。`timing` 记录收发的消息、每次提交由玩家还是单步发出（不是单步发出的都记为 `player`，跳盲标签自动打开卡包也在内）、授权的撤销和按键前后的状态；`pages.jsonl` 保存发出的页面。

- 前三行用正式包，其余用 `driven` 假包。Walk 从首个决策点开始，每种动作轮流用窗口点击和单步执行，次数写入 `coverage`。用 `--seed` 换开局，动作没有出齐时合并几局来看。
- Step 单步一次，再手动一次。Sale 用五张弱小丑牌换来先卖后买的建议，只应售出一张。Empty 在超级幻灵包里用掉火祭，手牌清空后没有建议，由玩家跳过。跳过之前暂停全自动，精简、完整和隐藏面板都要同时写出“已暂停”、能否跳过和怎么继续，不再询问，也不执行；不能跳过的情形由驱动拿走按钮来制造。Challenge、Endless 检查挑战和无尽中不发送消息，手动操作正常。
- Stakes 从白注到金注各开一局，核对选盲和第一手都有建议，单步执行一次。对照 `stake*` 截图：金注没有标记，其余难度在精简、完整、隐藏面板和窄窗口中各有一处“实验性”，位置不变，也不与其他文字重叠。`D-Orange_buy`、`D-Gold_buy` 在易腐、租金和单步提示同时出现时做同样的核对。
- Link 在金注和白注各断开三次。前两次自动重新连接，第三次后停止，按 F4 重试，拍下正在启动和连上之后的画面。“详情”页只在连着时显示“已连接”和包版本，精简面板不显示。
- Refuse 逐一给出登记和询问的错误、没有动作的结束和无法识别的动作。每次核对提示、零提交，以及改变选牌后不再询问。Order 给出顺序颠倒、重复、不属于当前局面和玩家操作之后才到的答复，还在授权后撤回建议。
- Cut 让正式包在授权后、提交后各退出一次，并在提交前用选牌和 F10 接管。提交前都不应有动作，提交后只结算一次。
- Break 分别在授权后、登记中、询问中和提交后断流。HangPage、HangAsk 实际等满 20 秒，期间按 F10；HangPage 中玩家继续操作，期限不变。
- Move 检查单纯的重排，Pass 检查跳过按钮停稳前没有指引。

## 兑换、购买并使用、重掷 Boss 和先移牌再执行

```sh
for sample in 1-24 4-24 4-12; do
    run --build "$PACKAGE" --limit 900 E-{Redeem,Use,Boss,Sell,Item,Moves}"$sample"
done
run --build "$PACKAGE" --limit 900 E-{Ends,Twins,Order,Hidden,Reasons,Unclear,Guard,Look,Marks,Sizes}-24
```

`E` 使用 `tests/client/advice.lua` 和 `tests/client/actions.lua`，两个平台都能运行。建议由 `driven` 假包给出，货架、持有的牌和余额由驱动准备。

- `Redeem`、`Use`、`Boss`、`Sell`、`Item`、`Moves` 分别是兑换优惠券、购买并使用、重掷 Boss、在出牌阶段售出小丑牌和消耗牌，以及移三张牌再出牌。每个用例依次走提交前接管（`key` 按 F10、`table` 点牌、`last` 在最后一次复核后停止）、受理后接管（`return` 在游戏回调返回时停止、`pending` 随后按 F10）、单步 `step` 和手动 `hand`。提交前接管必须零提交、零花费；其余只结算一次。窗口为 640×360，`timing` 的 `fps` 是每种情形的实际帧率。
- `Moves` 另在首次移动前、每次移动之后、选牌途中接管。已移的牌必须留在原处，没有出牌，并且按新次序重新询问。
- `Ends` 在两区移牌后弃牌、使用死神、售出。`Twins` 换位两张同面牌，再让目标在移动途中离区、被同面牌替换、离区后回到原位。`Order` 把移好的牌拖走：移回第一张、移好全部后拖走最后一张或打乱次序、单步选牌途中换位。移走的牌要重新指引，对不上的次序要重新询问，次序不符时零提交。
- `Hidden` 在琥珀之实下售出、移动背面小丑牌，再移牌后出牌和售出。`Reasons` 逐一核对不可用的原因。
- `Unclear` 在受理后遮住结算证据，核对不补交，恢复后只结算一次。`Guard` 在授权后改变余额、价格、对象、资格或按钮，核对零提交。
- `Look` 拍下每种新指引在各种窗口尺寸、隐藏面板和隐藏标记时的画面，最后检查先卖后买。`Marks` 拍下每个按钮的箭头和卡牌的金、绿、红三种框，核对箭头不挡文字、价格和相邻按钮，外框贴合指针下倾斜的牌。`Sizes` 检查四种特殊尺寸的小丑牌。

## 动作记录与公开计数

```sh
run --build "$PACKAGE" --limit 9000 H-Game-24
run --build "$PACKAGE" H-Each-24 H-House-24 H-Midas-24 H-Vampire-24 H-Dna-24 H-Psychic-24 H-Heart-24 H-Off-24
run --build "$PACKAGE" H-Sort-24 H-Turns-24 H-Player-24 H-Step-24 H-Hurry-24
python3 tests/counts.py "$RUNS/$GAME_RUN" "$RUNS/$EACH_RUN"
python3 tests/counts.py --same "$RUNS/$PLAYER_RUN" "$RUNS/$STEP_RUN"
```

`H` 使用 `tests/client/advice.lua` 和 `tests/client/record.lua`。玩家的动作都来自窗口输入；定向用例的起始牌面、卡包内容和中途添加的牌由驱动准备。`evidence/` 下的 `record.jsonl` 是动作记录，`wire.jsonl` 是与推理包往来的消息，`judge.jsonl` 是从游戏内部读出的真值。真值只供离线核对，不进入页面，也不发给推理包。

- `Game`：玩家打完一局，大多照建议操作，中间穿插拖牌、理牌、调整消耗牌、连续购买和选牌后取消。
- `Each`：玩家把每种命令至少做一次。
- `House`：背面的牌被打出、弃掉、使用消耗牌，包括符印和占卜。`Midas`、`Vampire`、`Dna` 核对改变或复制已打出的牌的小丑牌。
- `Psychic`、`Heart`：积分卡遇到不允许的牌型，或被停用。
- `Off`：中途加入和关闭再开启从空计数开始，继续存档接着原来的计数。
- `Sort`：牌序不变、只换排序方式也算一次命令，再点同一种不算。`Turns`：手牌和小丑牌由玩家和单步各向左、向右移一位，再隔位移动，核对记录、页面和 `previous` 中的位置。
- `Player`、`Step`：同一组动作分别由玩家和单步完成。`Hurry`：移牌、连续操作和页面被拒绝时怎样登记。

`counts.py` 列出见过和没见过的命令、从空计数开始的位置与原因，核对每页的真值是否落在推理包返回的范围内。真值在读取页面的同一刻取样。有页面没收到应答、离开卡包后丢了可选数、报出牌组里没有的牌面，或积分卡未计手数不符，都算失败。底注中途从空计数开始后，推理包不知道之前打出过的牌，到下一底注开始前，给出的张数允许低于真值，这些页在 `below it after an empty start` 下逐页列出。其余页面必须在范围内，任何一页都不能高于真值。`--same` 要求两次运行的记录除执行者和时刻外完全相同。

## 读档和推理包重启

```sh
run --build "$PACKAGE" --limit 900 R-Whole-24 R-Menu-24 R-Kill-24 R-Cut-24 R-Broken-24 R-Poison-24 R-Fatal-24 R-Follow-24 R-Loaded-24 R-OffPack-24 R-Trade-24 R-Between-24
# 退出再继续是一条链。每次运行新建一个目录，QUIT_RUNS 按先后记下全部目录。
QUIT_RUNS=()
while :; do
    run --build "$PACKAGE" --limit 900 ${QUIT_RUNS:+--resume "${QUIT_RUNS[-1]}"} R-Quit-24 || break
    QUIT_RUNS+=("$(ls -dt "$RUNS"/R-Quit-24-* | head -1)")
    [ -s "${QUIT_RUNS[-1]}/evidence/again" ] || break
done
python3 tests/saved.py steps "$RUNS/$WHOLE_RUN" "$RUNS/$MENU_RUN" "$RUNS/$KILL_RUN" "$RUNS/$CUT_RUN" "${QUIT_RUNS[@]}"
```

`R` 使用 `tests/client/saved.lua`，玩家的动作与 `H` 共用。同一段对局共 19 张页面，含选盲、打出背面牌、弃牌、结算、商店、刷新、开包和下一回合。`evidence/steps.jsonl` 逐页记录发出的页面和推理包返回的计数。

- `Whole`：不中断，作为对照。
- `Menu`：在每个中断点回主菜单再继续，最后新开一局核对标识不同。`Quit`：在每个中断点退出客户端，由下一个客户端继续。
- `Kill`：在每个中断点结束推理包进程。`Cut`：动作刚被游戏接受、还在结算时结束进程。
- `Broken`：逐一改坏存档字段，包括去掉全部字段，等同旧版本的存档。每次都要继续给建议。
- `Poison`：格式正确、数值矛盾的计数，分别来自存档和内存。正式包当场拒绝，核对它只交出一次，随后从空计数继续，推理包不因此重启。
- `Fatal`：假包收到计数后，在下一个命令登记时退出。核对同一份计数最多交给一个新进程，之后从空计数继续。
- `Trade`：另一段对局，含重掷 Boss、回合中售出、购买并使用和兑换优惠券。先在这些动作之后回主菜单再继续，再从头重来一遍，在动作刚被接受时结束推理包进程，两遍的页面和计数必须相同。售出、购买并使用和兑换之后游戏不存档，读档会回到更早的一步；随后出牌和刷新商店时才存，那时应接在原处。
- `Between`：正式包计数，建议由驱动替换成“移两张牌再出牌”。第一次移动之后结束进程，授权当即作废，重启后计数接着算；再单步做完整个动作。
- `Follow`：假包。建议仍然有效时，为移牌登记的页面被拒绝，包括单步移牌途中和后面还有弃牌的情形。建议和授权当帧作废，旧任务不能提交，无关的错误不影响建议。
- `Loaded`：调整消耗牌次序没有命令，计数原样交回。分别在读档前、读档补上命令后、推理包重启后、读回没有待补命令的存档后换位再换回。
- `OffPack`：关闭助手后从商店开包。游戏在点击时就存档，存档里只有标识，没有计数；读档后从空计数开始。

`saved.py steps` 要求每页的页面和计数都与对照逐字相同，并核对每次从哪一步接上：退出或回主菜单后回到存档的那一步，并补上欠着的命令；开着包选过一张牌时回到开包那一步；只重启推理包时是原来的页面。读档的两种用例允许 `blind.prepped` 不同，因为游戏读档时不恢复这个标志，不装模组也一样，这些步骤会单独列出。

### 存档对照

```sh
run --build "$PACKAGE" R-Bare-24 R-With-24
python3 tests/saved.py saves "$RUNS/$BARE_RUN" "$RUNS/$WITH_RUN"
# 卸载后继续打，与从未装过的存档对照，再装回来。
run --build "$PACKAGE" --resume "$RUNS/$BARE_RUN" R-Bare-24
run --build "$PACKAGE" --resume "$RUNS/$WITH_RUN" R-Bare-24
python3 tests/saved.py saves "$RUNS/$BARE_AGAIN" "$RUNS/$REMOVED_RUN"
run --build "$PACKAGE" --resume "$RUNS/$REMOVED_RUN" R-With-24
python3 tests/saved.py removed "$RUNS/$WITH_RUN" "$RUNS/$REMOVED_RUN" "$RUNS/$BACK_RUN"
```

`Bare` 不安装模组，`With` 安装，两者由 `tests/client/bare.lua` 用同一种子走同样的 14 步。`saves.jsonl` 记录每次存档的时机、调用位置和大小，`save*.txt` 列出存档里的每个值。`saved.py saves` 要求调用次数和时机相同；去掉模组的字段和游戏的对象编号后，其余的值也相同；轨道标签的牌型除外，游戏从次序不固定的表里抽取，两次不装模组的运行也会不同；并检查新增内容里没有种子和隐藏信息。`saved.py removed` 核对卸载后的第一次存档起不再带计数、标识不变，装回后从空计数登记第一页。

## 战绩

汇总、筛选、结算规则、持续运行的计划和写入中断不需要启动游戏：

```sh
python3 tests/results.py --luajit "$LUAJIT" --json "$CACHE/smods/libs/json/json.lua"
```

- `sums`：用 301 条构造记录试遍 13,824 种筛选组合，与 Python 另写的一份统计逐项比较。列表里混有写了一半的行和重复的结果。
- `rules`：每种结束方式、对局类型、决策的推演记录和档案。
- `many`：两万局的列表能读出，并给出读取和刷新的耗时。
- `full`：磁盘写满后恢复，没写进去的结果补上，原有内容不变。
- `queue`：写不进去时换档案、连续结束几局、只写进半行，恢复后各补一次。
- `journal`、`overflow`：进行中的文件有坏行，数字溢出。有提示，原内容保留，只结算一次。
- `legacy`、`untouched`：没有标识的旧存档，以及开局后没有操作就存下的存档。
- `scores`：出牌结算后更新最高单手，不每帧写。
- `deleted`：删除当前或另一个档案，包括还有内容没写、删除前有坏行，以及在分界行的每一个字节处中断。
- `page`、`notice`：换档案和筛选值消失后的战绩页；结果页、隐藏面板和关闭助手时的提示。
- `modes`：三种模式的设置和持续运行的选项，旧文件照常读取，互不覆盖，越界和损坏的行使用默认值。
- `plan`：计划的局数、打完本局停止、换档案、删除档案、写不进去和删不掉，完成局数只来自战绩。
- `planCuts`：换局时在写入的每一个字节处强制结束，读到的是换局前或换局后的计划。任一字节换成非法字节：只有一行时计划读不出，有提示；坏在最后一行时用上一条完整记录；坏的是两行之间的换行时，两行都读不出。整份文件只剩坏行时忽略并提示，最后一行只写了一半时也用上一条。
- `asks`：用真实的 `auto.lua`。重启后不回答，原局赢、输或被新局盖掉，满额或已标“打完本局停止”的计划不再询问，未满的和中断的照常询问；F6 只打本局，计划文件不变。
- `decks`：沿用和随机牌组的难度，每次只抽一次。
- `deal`：开局途中在每一步撤回，旧局和事件队列不变；再开一次只得到一局。
- `cuts`：一局从开始到失败，在写入的每一个字节处强制结束。列表里原有的行逐字节不变；新的一局最多一条，带结果的一行完整写进任一文件后，结果就不会丢。再把列表的每一个字节逐个换成无效字节，受影响的只有那一行。没有测试断电或磁盘自身丢失已写入的数据。

真机使用 `tests/client/results.lua`，玩家的动作与 `H` 共用：

```sh
run --build "$PACKAGE" --limit 600 G-Ends-24 G-Types-24 G-Steps-24 G-Actions-24 G-Look-24
# 下面的用例由几个客户端接着跑，直到 evidence/again 不再出现。
chain() {
    last=
    while :; do
        run --build "$PACKAGE" --limit 600 ${last:+--resume "$last"} "$1" || return
        last=$(ls -dt "$RUNS/$1"-* | head -1)
        [ -s "$last/evidence/again" ] || break
    done
}
chain G-Kill-24; chain G-Profile-24; chain G-Fault-24; chain G-Delete-24; chain G-Old-24
```

- `Ends`：重开、另开新局、从主菜单盖掉存档、失败和通关，再打进无尽模式。
- `Types`：一直关闭、中途开启、全部手动、两者都有。
- `Steps`：全部单步。建议来自测试用的假推理包。
- `Actions`：同样用假包，单步完成重掷 Boss、售出、先移牌再出牌、只移牌、购买并使用和兑换。每个动作只算一次决策，移动只计入操作来源；最后手动移一张牌，变成混合。
- `Kill`：出牌后、结算途中强制结束后继续，存档丢失，写到半行时强制结束，复制回来的存档再打一遍。
- `Profile`：两个档案互不混用，重启后仍在。第二个客户端可以用改过版本号的模组。
- `Delete`：停在明细时换档案，再从界面删除当前档案和另一个档案，重启后核对。
- `Old`：没有操作就存下的对局继续后全程单步，以及去掉标识的商店存档继续后不操作就退出。
- `Fault`：文件夹不可写和文件损坏，包括结果页、隐藏面板和关闭助手时的提示。用到 `chmod`，只在 Linux 运行。
- `Look`：空数据、长列表、筛选和明细在三种窗口大小下的画面。列表是构造的。

## 公开页面实机检查

```sh
run V-Route{1,2,3,4,5,6,7,8}-24
run V-House8-24 V-Acorn8-24 V-Bell8-24
run V-VoucherOwn8-24 V-VoucherTag8-24 V-VoucherBoth8-24
run V-Pulse8-24 V-Rules8-24 V-Unlocked8-24
```

`V` 使用 `tests/client/page.lua`，用例名末尾的数字是赌注难度，1 为白注，8 为金注。每张页面写入 `evidence/pages.jsonl` 的一行。驱动检查每张页面不含内部字段，背面牌只有规定的字段；`timing` 记录请求、动作和打乱次数。

- `Route`：用受控建议走过选盲、手牌、结算、商店和五种补充包，核对各阶段的页面和该难度的规则。
- `House`、`Acorn`：打乱牌堆次序、未知牌的归属、内部编号和“打出过”标记，每组 40 次，页面字节必须不变。`House` 覆盖全背面手牌、背面弃牌和翻开后弃掉的牌，最后改变一张已看过的弃牌，页面必须随之改变。`Acorn` 覆盖背面小丑牌。
- `Bell`：核对被强制选中的牌和选中次序。
- `Voucher`：优惠券标签使货架出现两张。`Own` 兑换本底注的一张，`Tag` 兑换标签带来的一张，`Both` 都不兑换，核对本店、下一次选盲和下一底注的 `voucher`。
- `Pulse`：小丑牌提示持续抖动时仍能请求；只有一帧就绪，或牌的正反面与画面不一致时不请求。
- `Rules`：逐项改动规则，核对面板上的原因和零请求，复原后恢复请求。`Unlocked` 使用全解锁档案。

## 手动指引实机对照

```sh
run B-G-24 B-P-24 B-S-24
run B-N-24 B-U-24 B-C-24 B-D-24
# C_RUN 取上一次 B-C-24 输出的目录名。
run --restart "$RUNS/$C_RUN/.local/share/love/Balatro/settings.jkr" B-O-24
run B-V-24 B-L-24
```

`B` 使用独立观察驱动 `tests/client/blind.lua`。以普通新局为起点，1280×720，在窗口中点击或按键。`evidence/timing` 记录请求、回包、窗口命中和实际状态，`request*.json` 是来源收到的局面，`window*-before.png`、`window*-after.png` 是输入前后画面。另查该运行的 `.local/share/love/Balatro/` 下命名截图。逐次检查 `result` 为 `ok`，并核对截图上箭头指着可选按钮，等待、失效或关闭后不残留。

- G：替换隐藏牌序、种子、内部随机字段和未展示商品，点重新分析，比对完整输入。首包序号 0 应报格式错误，重新分析后序号 1 可用。注入不兼容、非法、逆序和重复结果，临时加锁，改动按钮造成歧义或缺失；最后在格式错误状态手选小盲注。
- P：打开和关闭菜单，长按 R 同种子重开，选盲、回主菜单、切换两次档案、继续同牌面，遇到解锁提示由窗口点继续。对照 `public-blinds.png` 与请求中的 `blind_states`。旧回包不得影响重新建立的请求。
- S：起始资金与高牌等级提高。翻面、将背面牌与牌堆中的牌互换点数、揭示、同牌离区重入，手选出牌、收款、刷新商店、离开，检查每次新局面和迟到结果。
- N 没有安装推理包，核对提示后手选盲注；U 启用额外规则。C 在 4× 时关闭，再手选盲注；O 复制 C 的游戏设置和独立开关后重启，检查仍关闭并从窗口重新开启。
- D：在面板上按下，移到手牌上松开，检查牌桌没有收到释放。手选并弃五张后，在补牌中连续点击 4× 和关闭。为命中短窗口，期间只由客户端采集 `pending.png`。检查同帧按下并松开关闭按钮时 4× 仍待生效，恢复操作后仍为原版 2×，下一次手选牌恰好收到一次释放。
- V、L 固定两个跳过标签，分别使用第八底注高等级高牌与必须出五张的 Boss 起点。玩家连跳两盲，在唯一选择处等待，亲自选盲、出牌到胜负浮层。

### 手牌指引

```sh
run B-H-24 B-HF-24
run B-HT-24 B-HV-24
run B-HB-24
```

这些用例沿用 B 的窗口入口，选盲后由 `tests/client/hand.lua` 向当前请求交回受控结果。所有选牌、换位和提交都通过窗口完成。检查 `timing` 中的操作顺序、目标和提交后效，并核对命名截图与同次的 `request*.json`：

- H：即时出牌建议更新为弃牌，旧版本与开始操作后的更新被拒绝。部分、误选、多选、隐藏、纠正、重新分析后提交一次；核对 `wrong.png`、`corrected.png` 和下一页的 `discard`。
- HF：空结果、重复目标、超限、五张目标。四张时按钮旁没有箭头，五张时分别禁用点击、限制一次点击、隐藏按钮、锁定输入和暂时清空回调，恢复后原建议仍可用。摘除确认按钮、改错回调、增加同名目标或替换节点后，即使恢复原按钮也必须重新分析。最后手动出牌；把剩余弃牌设为零，旧请求和新弃牌建议都应被拒绝。
- HB：连跳两盲，进入要求五张牌才能计分的 Boss。返回菜单切换档案后继续，确认新请求的 `blind.name` 为 `The Psychic`，手出一张，检查少一手且零分。随后在隔离局面换成同分数要求的 `bl_eye` 再停用它，两次均应拒绝旧回包并发送更新后的规则。
- HT：将第二张牌设成与第一张相同的牌面，拖动交换，分别选择替代物和原对象。将当前目标移出后放回原位，输入内容相同，原回包仍应失效。
- HV：翻面后与牌堆中的牌互换牌面，完整页面应保持一致，再翻开确认页面变化。手动弃掉背面牌，再次互换牌面，页面仍应一致。手动打出背面牌，在出牌区实际翻开后，核对它列入 `discard`，背面弃牌仍只计入 `unseen`。

### 面板和窗口输入

```sh
run B-A-24 B-I-24 B-F-24
# I_RUN 为上一步 B-I-24 输出的隔离目录名。
run --restart "$RUNS/$I_RUN/.local/share/love/Balatro/settings.jkr" B-IR-24
```

- A：核对 `details`、`candidates` 的分页、长名称、评分和无效字段，下一版弃牌建议在 `revised` 不再显示旧候选。检查 `partial`、`wrong`、`ready` 和 `reanalyzed`。将指针悬停在牌上，点击空白，面板内右键、调速、拖过手牌、隐藏与呼出。`timing` 的 `blank room` 和 `panel isolated` 应指向同一次原生按下，已选两张不变，牌桌右键再正常清除选择。
- F：另需 `xwininfo`。在标题上按下鼠标，分别打开游戏菜单和将焦点移到私有显示的根窗口，松开后返回。检查 `menu-returned`、`blur-returned` 和 `timing`，面板手势不传入牌桌；两次恢复后的下一次手选各产生一次按下、释放和选牌。
- 另跑 `B-G-24`，对照 `locked`、`locked-compact` 和两张 `revalidated` 截图。等待时保留同一动作和耗时，移除箭头；解锁后重新指向原按钮，歧义或失效时清掉建议。
- I：第八底注，五张小丑牌、两张消耗牌和五张出牌目标。对照 `inventory`、`consumable` 与移走面板后的 `uncovered`。分别隐藏精简计时和完整速度，滚轮放大至 110%，拖至右下角锁定，尝试移动及缩放。在 1280×720、1024×768、1600×900 间切换，检查 `locked`、`narrow`、`hidden-narrow`、`restored-narrow`、`large`、`returned`。
- IR：仅复制游戏设置和独立偏好。核对 `restart`、`restart-narrow`、`restart-full` 的位置、锁、大小与两组字段。点隐藏指引和复位，检查 `reset` 位置、100% 和解锁状态，再显示指引、收起并手选盲注。不能恢复上次的目标。

## 单步出牌和弃牌

按[隔离客户端](#隔离客户端)准备 `GAME`、`CACHE`、`RUNS` 和 `run` 函数。失焦用例还需 `xwininfo`。沿用默认种子，使用全新隔离档案。每条命令中的每个用例都单独启动客户端。示例中 `4-12` 表示 4×、12 FPS 上限，不是实测帧率。

```sh
run S-MP1-24 S-AP1-24 S-MD1-24 S-AD1-24
run S-Cuts1-24 S-Gestures1-24 S-Draw1-24 S-Score1-24
run S-Guard1-24 S-Early1-24 S-Reply1-24 S-Pause1-24 S-Menu1-24 S-Exit1-24
for sample in 1-24 4-24 4-12; do
    run --jobs 1 S-Race"$sample" S-Race"$sample"
done
```

- `MP`、`MD` 是窗口手动对照，`AP`、`AD` 是单步。先在没有推理包时按 F9，再连接隔离建议源。误选第 5 张，目标为第 1、2 张。对比实际选中对象、提交数和补牌后的 `request*.json`。出牌后应剩 3 手、4 弃、16 分，弃牌后应剩 4 手、3 弃、0 分。下一建议不能自行执行。
- `Cuts`、`Gestures` 在首步前、纠错和选牌途中、选齐后用窗口点击、短按、右键、拖动和急停接管。另让 1 秒和 5 秒的旧任务到期。`Draw`、`Score` 在提交后的补牌和计分中操作，检查锁内停止和解锁后的手选。
- `Guard` 暂时禁用确认，随后摘除节点、切换公开盲注状态、改变余额、使原牌离区后重现、改变选择、关闭助手、延迟建议。`Early` 在纠错前更换确认目标，`Reply` 只在迟到结果交回时替换确认回调。`Pause`、`Menu`、`Exit` 覆盖菜单按下到打开、失焦、原局面与改变选择的对照、暂停中停止、重开和回主菜单。
- `Race` 在选齐时右键、按 F10 并在同一窗口回调释放旧任务。另用客户端内注入在最后复核后停止，在同目标重新分析、重新授权后唤醒旧任务，并让新授权等待临时锁，最后在游戏写入出牌张数后立即停止。窗口输入与内部注入分开记录。前者不能证明物理按键延迟，后者不能代替窗口按键。

检查每次 `evidence/result` 为 `ok`，并核看 `evidence/timing` 的序号、帧、单调时钟、输入、授权、任务、派发、原生调用和资源。`Race` 用 640×360 窗口，其他用例为 960×540。用 `initial` 到 `final` 的帧数差除以时间差检查实际帧率；主机繁忙时，两个上限未必能分出高低。

`native out` 的增量是游戏已接受的张数，不能用回调返回值代替。旧任务的 `old wake` 后只能有 `blocked`。`final` 后仍要能手选。截图在该次运行的 `.local/share/love/Balatro/` 下，对照 `wrong.png`、`running.png`、`stop.png`、`pending.png`、`confirmed.png`、`settled.png` 与 `player.png` 检查目标和实际提示。

## 单步、暂停与调速联验

先跑[单步出牌和弃牌](#单步出牌和弃牌)的手动、单步和接管对照。再用下方定向检查中 `X-X-24` 保存的原版 2× 设置启动 `J`。用 `--restart` 时，以 `timing` 的 `runtime` 行中游戏实际读到的倍率为准，`trial.json` 中的 `native` 是新建档案的默认值。用例名末尾是面板选择的倍率和帧率上限。`Restart` 则只检查原值，不选档。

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
- `Interrupt`：没有推理包、执行中和等待未回包时隐藏面板按 F10；在面板关闭、重开及来源断开、恢复后检查旧任务。`Pause`：菜单中 F8 关闭或 F10 停止，比赛信息弹窗中由夹具改变选择，另测菜单和失焦返回后原授权继续。`Reenter` 从主菜单继续，比较两份请求的公开手牌。`Quit` 在授权后退出；`Restart` 以同种子重启，仍需玩家授权。
- `Button`：零间隔选牌后确认按钮尚不可用，下一帧复核后才提交。`Draw`：补牌中登记另一档，等下一手才生效。重放旧任务不提交，再点单步才可出牌。`Score` 在途失焦后返回，计分中改速。`Cash` 用升级高牌的起点，等收款可用才换档。`Cut` 用 F10，`Take` 用牌桌右键接管（收款场景增加一张小丑牌），只在安全时恢复 2×。核对旧任务到期、资源和下一次手选或收款。
- `Clock`：观察器设置本次任务到期时间，分别等待 0.5、5 和 0 秒。核对 `due delta` 和独立 250 毫秒截止点的 `deadline`，以单调实秒计算。这是计时夹具，不测推理耗时。

## 全自动

`JimboPilot.auto` 只接受玩家的授权，其他模块只读状态。`on()` 表示会话还在，`kind()` 返回 `auto`、`series` 或 `nil`。`running()` 表示没有在等玩家，因菜单或失焦暂时停下时仍为真。`waiting()` 表示在等玩家或等牌桌恢复。`start()` 和 `resume()` 返回是否接受，`pause()` 没有返回值。`start('series')` 开始[持续运行](#持续运行)。`stop(原因)` 立即结束会话，返回原先有没有会话。`prefer(倍率, 模式)` 改 `auto` 或 `series` 的倍率，`pace(倍率)` 改当前操作者的倍率。`lines()` 返回原因和玩家现在能做的事。`step.start('auto')` 只由 `auto.lua` 调用。

```sh
run --build "$PACKAGE" --limit 900 F-{Keys,Away,Wait,Fault,Unclear,Unlock,Begin,Win,Loss,Drop,Look,Results}-24
for sample in 1-24 4-24 4-12; do
    run --build "$PACKAGE" --limit 900 --jobs 1 F-Cuts"$sample"
done
run --build "$PACKAGE" --limit 900 --jobs 1 F-Gaps-24
run --build "$PACKAGE" --limit 3600 F-Play-24
run --build "$PACKAGE" --limit 900 F-{Revise,Limit,Minute,Halt,Strategy,Show,Locked,Amid}-24
run --build "$PACKAGE" --limit 5400 F-Deep-24 F-White-24
```

`F` 使用 `tests/client/advice.lua`、`tests/client/auto.lua` 和 `tests/client/rollout.lua`，两个平台都能运行。`Play`、`Loss`、`Drop`、`Deep`、`White`、`Locked`、`Amid` 用正式包，其余用假包。输入来自窗口。`timing` 的 `command` 行是游戏接受的命令和执行者，`quiet` 行表示这段时间内没有任何新动作，`stopped` 行记录切点、保留的移动、提交次数和实际帧率，`granted` 行记录建议首次画出、成为最终建议后首次画出和签发授权的帧号。每个用例都要求先画后签发。

- `Cuts`：每次决策是移小丑牌、移手牌、出三张牌。依次在动作间隔、两次移动之间、提交前、最后复核后、游戏回调返回时和受理后停下，分别按 F10 和点牌。受理前停下必须零提交，受理后只结算一次。每次都重放旧任务；对同一批牌和同一个按钮重新授权，新授权停在提交前时，旧任务仍然无效，放行后只提交一次。窗口为 640×360。
- `Keys`：授权已经签发、即将提交时，依次按 F7、F6、F8，回主菜单，重开新局。每次零提交，旧任务之后一直无效。另在第一次移动之后让推理包拒绝新页面，后面的动作必须取消；重新登记再被拒绝时，停下等玩家。最后按住面板标题：只按住时照常代打；按住时按 F7 或 F6，继续按住超过原定的执行时刻，零提交。
- `Away`：菜单和失焦各在动作之间、移动途中出现一次，返回后重新读取并自动继续。离开期间再各收到一次 `error`，返回后必须停着，不再询问。玩家按 F7 暂停后，这些都不能让它恢复。再打开“失焦继续”核对不停。最后检查菜单中按 F10、F8 关闭后重开、回主菜单和重开新局。Windows 的隐藏桌面没有焦点，改用最小化；Linux 的私有显示没有窗口管理器，只测失焦。
- `Wait`：登记和询问各悬置一次，核对画面持续更新、F10 当帧撤权、迟到结果不引出动作。
- `Fault`：断流三次，穿插没有建议的局面。每次都停在等待玩家，计数沿用，单步可用，按 F7 才继续。
- `Unclear`：先遮住售出后的余额，等 30 秒后依次打开菜单、切出窗口（Windows 上最小化）再返回，不计离开的时间实际等满 90 秒，恢复后只结算一次；再让按钮处于冷却，点击不被接受，立即停下。两次都不得补交。
- `Unlock`：依次弹出小丑牌、牌组和连续两个解锁提示，自动点继续，命令数不变。暂停时由玩家自己点。
- `Begin`：推理包没有就绪、难度不在兼容记录内、挑战模式不能开启，核对提示。
- `Win`：从选盲开始，经过出牌、收款、商店，到第八底注 Boss 的胜利页，随后由玩家进入无尽，核对不能开启。间隔为 0，`shown-*.png` 是每种动作执行前玩家看到的画面。`Loss`：抬高分数要求，打到失败页，再开一局核对不会自己开始。两者都核对只结束一次，结果页上没有新的询问和动作。Windows 上的 `Loss` 另按 F10、点牌各接管一次。
- `Results`：全自动打完的一局在战绩里只记一条，类型是纯自动；另一局暂停过、由玩家接管打出一手，再开启打完，类型是混合。决策次数和执行者都与受理的命令一致。两局途中都让战绩写不进去，核对结果页、暂停和没有建议时的提示互不遮挡。
- `Drop`：正式包在授权后、受理后各退出一次。
- `Gaps`：间隔 0、0.5、5 秒在 1× 和 4× 下按实秒核对，含多次移动的动作内部没有间隔，暂停后继续仍等满间隔。再核对停止、暂停后恢复手动倍率。
- `Play`：正式包从首个决策打到本局结束或时限，`coverage` 列出命令种类和次数。中途停下算失败。
- `Look`：拍下手动、运行、暂停、停止、接管和各设置页在三种窗口尺寸下的画面，核对设置重新读入后不变。

推演由 `tests/client/rollout.lua` 检查：

- `Revise`：手动。建议先更新，再原样确认；确认期间每一帧都是同一张动作表。选牌、移牌、单步授权、提交和 1.5 秒之后的结果都不能改变建议。预算之外 5 秒没有结束，按故障处理；深度推演期间换了页面而登记没有应答，仍在 20 秒时按故障处理。隐藏指引后，详情页同时写出下一步点哪里和推演详情，翻页时也一样。最后依次换三种策略，核对 `think` 和 `budget_ms`。
- `Limit`：全自动，1× 和 4× 各一遍。到时限才执行已完成阶段的结果，提前结束就提前执行，唯一选项和没有触发推演的不等，间隔从最终建议算起。`timing` 的 `acted` 行是从即时建议到签发授权的秒数，`waited` 行是面板、`advice.point` 和战绩文件里的耗时，三者必须一致。最后一次不发送结束消息，6.5 秒时必须停下。
- `Minute`：深度。登记和询问各拖 17 秒，再推演满 60 秒，合计超过 90 秒也不停。执行之后遮住结算证据，仍在 90 秒时停下。
- `Halt`：推演进行中按 F10、F6、F7、F8，点牌接管，失焦，打开菜单，断流，回主菜单。之后到达的更新和结束都不引出动作。暂停后继续，只等还没结束的推演。
- `Strategy`：旧设置文件，手动和全自动分别记忆，运行中切换从下一个决策起生效，战绩为混合策略，推演次数只数收到 `thinking` 的决策。
- `Show`：推演中的精简面板、控制页、自动页和隐藏面板，各三种窗口尺寸。
- `Deep`：同 `Play`，策略为深度。`coverage` 的最后一行是决策、推演次数和平均耗时。
- `White`：全新档案，白注，不指定种子，因为指定种子的对局不解锁任何内容。全自动打完一局，逐页核对 `locked` 和 `tags_locked` 与游戏的收藏列表完全一致，多一个、少一个都算失败。游戏平时在下一局开始时才弹出解锁提示，驱动在内容解锁后提前调用游戏自己的 `unlock_notify()`，核对助手自动继续。打完后再开一局，游戏自己弹出的提示留给玩家。
- `Locked`：与 `White` 相同的逐页核对，只打几步，途中解锁一张牌、发现一种版本。
- `Amid`：正式包正在推演时按 F10、点牌、按 F7、让推理包退出、强制结束它、打开菜单和失焦（Windows 上是最小化），各命中一次。

## 持续运行

`JimboPilot.series` 保存计划，不含授权。`plan()` 返回当前档案的计划或 `nil`，`sum()` 是这次运行的战绩汇总。`JimboPilot.auto.between()` 表示停在结果页或正在开下一局，`asking()` 表示等玩家决定要不要继续，`answer(是否)` 是玩家的决定。`series.draw(list)` 返回随机牌组这一次抽到的牌组，验收工具在外部替换它来固定次序：

```lua
local order, n = {'b_blue','b_plasma'}, 0
function JimboPilot.series.draw(list)
    n = n+1
    for _,deck in ipairs(list) do if deck.key == order[n] then return deck end end
    error('not on offer: '..tostring(order[n]))
end
```

```sh
run --build "$PACKAGE" --limit 600 N-{Count,Last,Page,Wipe,Early,Decks,Away,Fault,Files,Notices,Look}-24
chain N-Kill-24; chain N-Ask-24
run --build "$PACKAGE" --limit 3600 N-Play-24
```

`N` 使用 `tests/client/series.lua`，两个平台都能运行。`Play` 用正式包，其余用假包。每局一开始由驱动改成一手就赢或一手就输，缩短时间；下一局仍由助手让游戏开。`timing` 的 `run` 行列出每局的标识、种子、牌组、难度和由谁开始，`told to begin` 行是助手或玩家让游戏开局的时刻。`chain` 见[战绩](#战绩)。

- `Count`：从面板选 3 局开始，之后没有输入，依次胜、负、胜。核对首次提醒、恰好 3 局、默认 3 秒、牌组和难度沿用、种子随机、倍率、进度、运行时间，以及“本次持续运行”筛选。
- `Last`：不限局数，点“打完本局停止”，再取消，再点上，本局打完即停。
- `Page`：立即、自定义和胜利多停的实际秒数；暂停后重新计时；倒计时中点取消，按 F10、F6、F8，点结果页的新开局和主菜单，都不开下一局。
- `Wipe`：清屏途中按 F7、F10、F8，点击画面和点取消，旧局保持不变，没有第二次开局。通关局撤回后仍能进入无尽并收款。
- `Early`：新局已出现、还没有建议时按 F10，在控制器锁定时点盲注，在等待建议时跳盲。之后到来的建议不引出动作。暂停后继续的还是同一份授权。
- `Decks`：沿用牌组；替换 `series.draw` 固定随机次序；沿用和抽到的难度不支持时各停一次，不重抽，另开一局后询问；面板列出不支持的牌组。难度由驱动从兼容记录里去掉。
- `Kill`：分别在局中、结果页倒计时中和新局刚出现时强制结束，再正常退出一次。每次重启后只询问，F7 不算回答，F6 只开启本局的全自动，计划不变；接着打原来那局、从另一局接着计、放弃各至少一次；每局只有一个结果，进度与战绩一致。
- `Ask`：重启后不回答。目标 1 局时手动输掉原局，再开新局不询问，计划已删除；目标 3 局时按 F6 打完原局，不跨局，计划文件不变，下一局询问时已计入 1 局，再从自动页开始单局、停止并继续。
- `Away`：倒计时中失焦（Windows 上最小化），返回后重新计时；打开“失焦继续”后照常开局和打牌。
- `Fault`：推理包在局中和结果页退出，以及第三次退出后用 F4 重试。每次计划都保留，由玩家继续。
- `Files`：计划文件损坏、写不进去，有提示，对局照常，不误开局，恢复后补写。
- `Notices`：不指定种子的第一次通关会带来一串成就和解锁提示，等它们显示完才开局。新局上弹出的解锁提示自动点继续。
- `Look`：各状态和设置页在三种窗口大小下的画面。
- `Play`：正式包打完一局，第二局执行 25 个命令后停。核对两局的战绩、设置和进度。

## 整局运行

`Z` 让正式包从首个决策打到胜负，开始之后没有任何输入。对局都在金注上，不指定种子。客户端先在游戏的档案页点“解锁全部”，所以 15 副牌组和金注都可用。

```sh
run --build "$PACKAGE" --limit 5400 Z-Gold-60
run --build "$PACKAGE" --limit 14000 --decks b_red,b_blue,b_yellow,b_green,b_black Z-Long-60
run --build "$PACKAGE" --limit 900 --decks b_red,b_blue,b_yellow Z-Quick-60
chain Z-Joint-24
python3 tests/whole.py client "$RUNS/$QUICK_RUN"
python3 tests/whole.py single "$RUNS/$GOLD_1" "$RUNS/$GOLD_2" "$RUNS/$GOLD_3"
python3 tests/whole.py series "$RUNS/$LONG_1" "$RUNS/$LONG_2" "$RUNS/$LONG_3"
python3 tests/whole.py joint "$RUNS/$JOINT_RUN_1" "$RUNS/$JOINT_RUN_2"
```

- `Gold`：红牌组，全自动的默认设置。
- `Long`：持续运行，一次授权。点 **开始持续** 是最后一次输入，面板保持展开。`--decks` 列出几副牌组就打几局，次序由它固定，种子仍随机。
- `Quick`：同 `Long`，但每个盲注只有一次出牌、没有弃牌，几分钟就能打完，用来检查工具。
- `Joint`：接近终局的构造局面。同一局里先照指引手动，再单步，开启全自动后点牌接管，退出客户端；第二个客户端读档，再用全自动打到胜利。战绩只有一条，类型为混合。

运行中看 `evidence/progress.txt`。`events.jsonl` 由驱动按游戏的实际情况记录：开局、游戏接受的命令和执行者、按钮回调、窗口输入、结果页、计划和设置。中途停下时另写 `stop.txt`，存档留在该次运行的目录里。

`tests/whole.py` 在运行后核对，有一项不符就返回非零：

- 授权生效之后没有输入，所有命令都由全自动执行，没有停下、故障和被拒绝的局面。
- 开局、结果页和战绩的局数相同，每局一条，而且模组自己读得出来。结果、底注、回合、最高单手、失败的盲注、种子、执行者、决策次数、开始时刻和用时都与事件日志一致。推演次数和决策耗时按 `timing` 里的消息时刻另算，只算真正用于已执行决策的询问。推理包身份取自它的清单。
- 每个命令执行时的倍率、间隔和策略正确。牌组次序正确；结果页停 3 秒，只有游戏正在提示解锁时才可以更久。
- 计划进度逐局加一，含最后一局，打满后计划文件已删除。通关在胜利页出现之前就入账，失败与失败页同时入账，两种先后都算对。
- 公开计数与[裁判记录](#动作记录与公开计数)不矛盾，只在每局开始时从空计数登记。裁判、动作记录和发送时刻里出现过的每一页，都要有登记和应答。

`client` 只看单个客户端。`single` 和 `series` 是整批验收，还要核对：

- `single`：恰好三个 `Gold`，至少一局通关。
- `series`：全部 `Long` 合计 15 局，15 副牌组各一次。可以是一个客户端 15 局，两个分 8 局和 7 局，三个各 5 局，或五个各 3 局。
- 目录不重复，都在同一个批次目录下，即父目录相同，所以每批验收要用新的 `RUNS`。没有混入别的用例，每个客户端用的模组与当前检出逐文件相同。

`joint` 也核对读档之后的公开计数。`tests/test_whole.py` 用构造的记录检查这个判定，上面每一条都有植入的错误。

```sh
(cd tests && python3 -m unittest test_whole)
```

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

## 库存消耗牌

`{kind='use', item=1, cards={1,2}}` 指向页面 `consumables` 中的第一张库存牌及 `hand` 的前两张手牌。无需选择时省略 `cards` 或传空表。能否使用和允许的张数由客户端按游戏规则核对，要挑选或改变小丑牌的效果只认正面可见的小丑牌，生命十字章只看小丑牌的数量和空栏位。使用后 `consumeable_usage_total` 随之更新；塔罗牌和星球牌还会更新 `last_tarot_planet`，幻灵牌不会。见[使用指引](features/consumables.md)。

```sh
run Y-MS1-24 Y-MH1-24 Y-MM1-24
run Y-AS1-24 Y-AH1-24 Y-AM1-24 Y-GS1-24
for sample in 1-24 4-24 4-12; do
    run Y-RS"$sample" Y-RH"$sample" Y-RM"$sample" Y-RH"$sample"
done
```

使用默认种子。第二个字母 S、H、M 分别为太阳、倒吊人、隐者。以 M 开头的用例走窗口手选，A 由窗口授权单步，R 在授权与派发间停放本地任务，分别检查窗口急停、到期旧任务、最后复核后先停、重新授权、锁定、原生接受后再停。G 检查非法参数、隐藏牌面配对、暂时禁点、控件替换、离区重现和同名牌换位。

核对 `evidence/timing` 中的 `initial`、`dispatch`、`native in/out`、`settled` 和 `player`，手动与单步的首次及结算后 `request*.json` 应分别一致。仅授权的两张牌变红桃或从牌组移除，隐者使余额从 4 变为 8；每次只耗用一张，下一次手选应命中。核对隔离档案截图 `wrong`、`partial`、`ready`、`full`、`hidden`、`waiting`、`stopped` 和 `settled` 中的按钮与警示。

```sh
run Y-BW4-24 Y-BE4-24 Y-BX4-24
run Y-AX1-24 Y-AA1-24
run Y-NM1-24 Y-UM1-24
```

- BW、BE、BX：在翻转小丑牌的首领盲注下，分别检查命运之轮、灵质和妖法。仅改变背面小丑牌的版本时，前两份请求的 `jokers` 应完全一致，内容只反映在 `hidden_jokers`。翻正后，有可见的无版本小丑牌才接受使用建议；授权后失去资格，`native refused` 前须为零提交。恢复条件后，重新授权只使用一次。
- AX、AA：金注手牌阶段使用库存妖法、生命十字章。正面小丑牌的永恒属性变化应使原授权失效，背面仍保持未知。核对新授权只耗用一次，永恒牌留在场上，其他牌按实际效果移除。
- NM、UM：在商店中使用库存里的隐者。选中后急停保留原牌，重新授权后余额从 51 变为 71。UM 仅在核对使用结果的一刻遮住计数，`unconfirmed` 应显示“结果待确认”；再次按单步不能重试，玩家仍可自行前往下一回合。

## 商店单步验证

除售出外，[商店指引](features/shop.md)的建议只在 `state='SHOP'` 生效。动作格式：

- `{kind='buy',area='shop_jokers',slot=1}`：普通买入，`slot` 从页面对应区域的第一张牌起算，价格见 `cost`。资金和容量须允许入库。
- `{kind='buy_use',area='shop_jokers',slot=1}`：购买并使用，不要求消耗牌栏有空位。
- `{kind='redeem',area='shop_vouchers',slot=1}`：兑换优惠券。
- `{kind='sell',area='jokers',slot=1}`：售出，任何阶段都可以，区域也可以是 `consumeables`，售价见 `sell_cost`。背面小丑牌也接受，不给出名称、售价和贴纸。
- `{kind='reroll'}` 或 `{kind='leave'}`：重掷或离开。`reroll_cost` 是本次费用，`bankrupt_at` 是余额下限。

来源只引用本次页面，不能传入按钮或游戏对象。

按上文准备隔离环境和 `run` 函数。在 Bash 中使用默认种子。`D` 使用普通白注、高等级高牌、起始资金和两张小丑牌；准备至第一家商店后，窗口输入和受控建议分别走游戏和助手的正常入口。`Playing` 调整货架类型概率，`Item` 增加持有的消耗牌。为区分实际帧率，最后一组用较小窗口，单独在低负载下运行。

```bash
run D-{Normal,Manual,Before,Final,Mouse,Accepted}_{buy,sell,reroll,leave}1-24
run D-{Return,Transfer,After,Window}_buy1-24 D-{Return,Window}_sell1-24 D-After_{reroll,leave}1-24
run D-Trade_sell1-24 D-Item_sell1-24 D-{Playing,Planet,Guard,Limits,Renew}_buy1-24
run --jobs 3 D-Credit_sell{1-24,4-24,4-12} D-Credit_sell{1-24,4-24,4-12}
```

每次检查 `evidence/result`、`timing` 和 `request*.json`，对照隔离档案中的截图。`timing` 前三列是顺序、帧和实秒；状态行从事件名后依次记录余额、购买数、重掷数、货架、小丑牌和消耗牌的本地编号、三种商店锁、阶段和单步状态。编号只用于隔离观察。

- `Manual` 与 `Normal` 对照手动和单步，比较同一局面、目标、资源、最终库存与阶段。`Mouse` 在首步前点牌接管，`Before` 在最后一步前按 F10，`Final` 在最后复核后注入停止，三者均不得提交。`Accepted` 在确定后效后停止。核对旧任务、迟到回复和下一次玩家操作。
- `Return` 在原生回调返回处停止，`Window` 从同一动作发出后用窗口 F10。购买另在同物入库前后用 `Transfer`、`After` 切断，入库、购买次数和余额必须吻合。重掷、离开的 `After` 在原生取锁后用窗口 F10。以实际命中顺序为准。
- `Trade` 先卖后买，两次授权。`Credit` 命中售出已入账、原物未离区，随后只观察新的购买建议。每档两次，核对 `fps`、取锁、入账、停止、离区及最终余额。`Item` 售出消耗牌，`Planet`、`Playing` 检查消耗牌和游戏牌进入各自区域。
- `Guard` 由玩家重掷后，分别改变余额、替换同槽同面商品、同时改变两者，再查离区重入、价格、按钮和选择。`Limits` 对比隐藏信息变化前后的完整输入，并核对各种拒绝原因。余额为零且两张小丑牌均为永恒时，只接受离开。`Renew` 对同一目标重新授权，旧任务不得生效；临时禁用按钮时等待，恢复后只提交一次。

```bash
run D-{Full,Move}_sell1-24 D-{Orange,Gold,Unclear}_buy1-24
run D-Hold_{reroll,leave}1-24 K-Hold_pass1-24
```

- `Full` 在满栏且两区都有选择时核对两条路径：原生联动取消后可继续售出；同一帧另选货架商品则停止。`Move` 拖动两张相同的牌，区分手动换位、单步中换位、离区重入和同槽替换。核对实际售出对象和剩余对象。
- `Orange`、`Gold` 检查易腐轮数、租金、变化后的失效，以及背面小丑牌在原位保持未知。`Guard` 的余额、换货及组合三种变化须显示失效；`Renew` 只显示等待。
- `Hold` 在窗口按住重掷、离店和跳过卡包按钮。核对未按下时建议可更新，按住期间拒绝迟到回复、无重复请求。拖出取消保留原目标，原地松开只提交一次。
- 对照 `Manual` 和 `Normal` 的交易前后请求。`Unclear` 在购买回调后临时改变余额，入库且购买数已变仍须待确认；F10、F9 和旧任务都不得补交，恢复余额证据后只确认一次。

### 卡包

[开包和选择](features/packs.md)分属不同请求。每个下标都从本次请求的 1 开始：

- 商店：`{kind='open',slot=1}` 对应 `shop_booster[1]`，费用见 `cost`。未开包时 `pack_cards` 为空，`pack_choices` 为空值。扣款、购买次数增加和新包区出现后，按实际揭示的内容请求一次。
- 包内：`pack_size` 是开包时的候选张数，`pack_choices` 是当前剩余次数。`{kind='pick',slot=1}` 指向 `pack_cards[1]`。当场使用的牌沿用消耗牌的目标规则。例如 `{kind='pick',slot=1,cards={2,3}}` 选择该牌并作用于手牌 2 和 3。原物入库或使用后，等待剩余次数减少或退出包区。
- 永恒、易腐和租赁写在牌的 `ability` 中，剩余轮数为 `perish_tally`，每回合租金为页面的 `rental_rate`。公开条件改变后，旧建议与授权失效。
- `{kind='pass'}` 跳过本包剩余选择。退包须看到原控件移除、阶段恢复。重新进店后，下一次操作只认新请求中的目标。

```bash
run K-{Manual,Normal,Window}_{pick,pass,sun,remove}1-24
run K-Normal_{double,standard}1-24 K-Guard_{pick,sun}1-24
run K-Order_remove1-24
run K-{Follow,Take}_remove1-24
run K-Gold_{terms,ankh,hex}1-24
run K-Unclear_{open,pick,pass,sun}1-24
for sample in 1-24 4-24 4-12; do
    run K-Race_pick"$sample" K-Race_pass"$sample" K-Race_remove"$sample" K-Race_remove"$sample"
done
```

- `K` 使用隔离档案，在首店测试。夹具提高初始资金和高牌等级；`sun`、`remove` 指定秘术包内第一张为太阳或倒吊人。`pick` 选小丑牌，`standard` 选游戏牌，`double` 使用可选两次的超级小丑包，第二次选择仍需新授权。`pass` 先选中牌以保留旧按钮引用，再跳过。
- `Manual` 由窗口点牌和按钮；`Normal` 用 F9 并重复触发；`Window` 先在到期任务前点另一张牌接管，再重新授权，在原生接受后按 F10。`Race` 分别在首步、确认前按 F10 并同帧释放旧任务，另在最后复核后和原生接受后同步停止。每次重新授权前重新设置采样倍率。检查 `timing` 的实际派发速度和帧率、原生接受与自然后效的先后，以及下一次玩家输入。
- `Guard` 核对未开包与背面目标的成对请求、费用和选择数变化、按钮重建、对象离区重入、两包同面牌及旧任务。`Unclear` 只在同步回执检查时遮住一项原生证据，同帧恢复；自然结算后 F9、F10 和旧任务仍不能补交。
- 金注 `Gold_terms` 核对待选、确认时的租金与易腐轮数，分别改变租金和轮数，旧授权不得提交。`Gold_ankh` 和 `Gold_hex` 改变背面及正面小丑牌的永恒状态，核对请求、撤权和重新授权后的实际保留、移除、复制或版本变化。

`K-Order_remove1-24` 在秘术包内分别移动小丑牌和手牌，再用倒吊人。每次移动和最后的使用各需一次新授权。核对 `move`、`ordered`、`effect targets` 和牌组后效：原第 1 张移到第 3 位，移除的是新顺序前两张。重排不花选取次数，也不重复扣包价。

`Follow`、`Take` 在同一类包中改用库存太阳。手动把第一张目标拖到第三位后，原指引仍跟随同两张手牌。`Take` 在授权后才拖动，旧任务必须停止。再次单步只耗用库存太阳，核对目标花色、使用次数及剩余包内选择。

## 选盲、跳盲与回合收款

选盲时，`blind_choices` 和 `blind_tags` 给出三个盲注和可见标签，轨道标签指定的牌型在 `orbital_choices`。首领盲注和尚未开放标签的教程不能跳过。`state='ROUND_EVAL'` 时可以回复 `{kind='cash'}`，`round_dollars` 是实际可领总额。有重掷资格时还可以回复 `{kind='reroll_boss'}`。

手动等待时只保留显示文字。开始操作后若暂时禁点，`plan()` 可返回原动作，`ready=false` 且 `node=nil`。只在重新就绪并复核同一目标后才允许派发。旧按钮消失、被替换或动作失效后须重新分析和授权。

```sh
run C-MM1-24 C-MA1-24 C-LM1-24 C-LA1-24
run C-MP1-24 C-LP1-24
run C-MG4-24 C-LG4-24
for speed in 1-24 4-24 4-12; do
    run C-MR"$speed" C-LR"$speed" C-MR"$speed" C-LR"$speed"
done
run B-G-24 B-P-24 B-S-24 B-V-24 B-L-24 B-N-24
```

`C` 使用 `tests/client/round.lua`。首字母 M 从第八底注、40 金、高等级高牌、五张小丑牌和两张消耗牌起步。选小盲注，窗口手打一张，等提现按钮出现。此时可收款或重排五张小丑牌。核对基础奖励 3、剩余手数奖励 3、利息 5，`round_dollars` 为 11，余额从 40 到 51 一次，再由玩家刷新。L 从投资标签、双倍标签和灵媒起步。连跳两盲，检查标签和跳过次数，拒绝跳过 Boss。选灵媒后手动打完四手，停在失败浮层。

第二个字母 M 为玩家手动，A 为正常单步。比对对应的 `evidence/request*.json`、`timing` 中的目标、阶段、标签、金额和下一次玩家输入。G 替换隐藏信息、错换回调、摘下或替换按钮并改变相关资源，复原后由玩家点击接管。R 记录同帧急停、旧任务到期、最后复核后停止、重新授权、临时禁点和接受后停止。分别核对窗口事件和内部切点；每个动作只能接受一次。检查实际帧率能区分压力样点，并查看隔离档案内的命名截图。

跳盲指引写出标签提示里的当前金额，按已出牌手数、未用弃牌次数或跳盲次数计算，跳盲次数计入眼前这一次。页面给出 `hands_played`、`unused_discards` 和 `skips`，不另写金额。比较以下运行的请求、窗口截图和实际余额：

```sh
run C-HA1-24 C-DA1-24 C-KA1-24 C-TA4-24
run C-MW1-24 C-LW1-24
run C-MU1-24 C-LU1-24 C-CU1-24
```

- H、D、K 分别核对 Handy、Garbage、Skip 的原生提示。改变计数后，旧授权必须撤销；提示未揭示时，指引只写“未知标签”。重新揭示后再次授权，核对入账。
- T 从游戏教程入口开始，通过窗口略过各段提示、打完小盲注、提现、离店。核对标签行未开放时 `blind_tags` 的 `Small` 和 `Big` 都是 `null`，且不接受跳过，商店教程结束后能跳过大盲注，停在 Boss。
- P 在选盲、跳盲和提现按钮上按住鼠标，先移开松手，再测试原地松手。按住期间不发新请求，也不接收迟到建议。取消时已有指引仍指向原按钮；若尚未收到建议，松手后重读局面请求一次。游戏接受后要到下一决策点才再请求。检查 `holding`、`held frames`、`request` 和 `accepted` 的顺序。
- W 在游戏接受后先按窗口 F10。与 R 的内部切点分开看，须在下一决策就绪前命中。手动提现后直到结算板退出应等待就绪；对照 G 在原地移除按钮回调时应报失效。
- U 在最后复核后触发原生按钮冷却，让真实点击不被接受。M、L、C 分别针对选择、跳过、提现。窗口 F10、再次 F9、旧回包和旧任务均不得造成补交。按钮冷却结束后仍无接受证据，应持续显示“结果待确认”。

## 手牌和小丑牌重排

`moves` 按执行顺序列出移动。每一步的 `area` 是 `hand` 或 `jokers`，写在动作上则用于全部步骤，一次建议可以移动两个区域。该区须至少有两张牌，且都能拖动。`card` 是**本次请求发出时**的下标，`to` 是**这次移动后**的落位，两者均从 1 开始。例如：

```lua
{kind='reorder', area='hand', moves={{card=1,to=8}, {card=2,to=8}}}
```

八张手牌中，先把原第一张移到末位，再把原第二张移到末位。第二步移动的是此时的第一张。空列表、非连续数组、越界或无需移动的步骤会使整条建议失效。`plan().moves` 在 `ready` 时给出本步真实对象 `card`、当前位置 `from` 和落位 `to`。手动拖动按实际顺序更新，授权期间则只认可本步预期的次序变化。使用说明见[移动手牌和小丑牌](features/reorder.md)。

页面只写当前次序。换位落稳后，下一份请求按新次序列牌。

按上文准备独立客户端与 `run` 函数。`O` 由 `tests/client/reorder.lua` 驱动；`H`、`J` 分别表示手牌、小丑牌。默认种子、普通白注、独立启动。用例中的同面牌、持有的小丑牌和高等级高牌是测试起点。窗口操作与客户端内的竞争条件注入分别记录。

```sh
run O-HM1-24 O-HA1-24 O-JM1-24 O-JA1-24
run O-HCut1-24 O-JCut1-24 O-HGuard1-24 O-JGuard1-24
run O-HView1-24 O-JView1-24 O-HPending1-24 O-JPending1-24
run O-HReturn4-24 O-JBlind1-24
run O-JCash4-24 O-JShop4-24
run O-HSelect1-24 O-JSelect1-24 O-HSilent1-24 O-JSilent1-24
run O-HRecover1-24 O-JRecover1-24 O-HChanged1-24 O-JChanged1-24
run O-HReplace1-24 O-JReplace1-24
for sample in 1-24 4-24 4-12; do
    run O-HRace"$sample" O-JRace"$sample" O-HRace"$sample" O-JRace"$sample"
done
```

- `M` 通过窗口拖动，`A` 按一次 F9。核对 `evidence/timing` 中的两次实际落位、最终全序、资源与下一次手选，并比较同一区域两次运行的 `request1.json` 和 `request2.json`。`Cut` 在首次落位后由玩家拖动第二张，检查原移动保留、后续派发取消、指引从新位置继续。
- `Select` 在回包前点击牌，核对新请求的选择、旧回包拒收、手动指引和重新授权。`Silent` 不返回建议，窗口连拖两次，比较 `request1.json`、`request3.json` 与 `M`、`A` 的起止请求。重新分析后的页面应完全相同。
- `Guard` 在授权后交换同面牌，让原对象离区并在同一帧回到原槽，再改变选择。旧授权每次都应被挡住，最后一次新授权才能移动。`View` 成对比较背面牌的可见输入，翻面后检查非法下标、区域、临时不可见和牌面或售价变化。
- `Recover` 只在第一次落位的同步核对时遮去一个位置编号，等游戏自行恢复后检查新建议、无续做。`Pending` 持续遮去编号；`Changed` 在缺证后换位再手动拖回；`Replace` 让同一对象离区再回到原位。后三者都应保持待确认，未重试，玩家仍能操作。
- `Return` 窗口出牌、收款、离店、再选盲，按固定位置弃牌至原对象重现，释放旧任务并再次手选。`Blind` 在选盲画面移动小丑牌，保留原有选择和跳过操作。
- `Cash` 和 `Shop` 在收款与商店画面各做三轮小丑换位：手拖两次、首步后停止再授权、一次授权移两次。核对最终回到原序、六次实际落位和余额，再通过窗口收款或离店。
- `Race` 使用 640×360，其余使用 960×540。检查窗口 F10 同帧撤权与旧任务释放、重复授权、最后复核后内部停止、临时锁、首次及末次落位后内部停止。用 `start` 至 `final` 帧数差除以实秒差核对实际帧率。`result` 为 `ok` 后还要看 `timing` 与隔离档案下的 `first`、`second`、`details`、`hidden`、`takeover`、`left`、`pending`、`player` 等截图，核对实际方向、位置、状态和窗口命中。
