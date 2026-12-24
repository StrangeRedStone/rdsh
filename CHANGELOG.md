# Changelog

本文件记录 rdsh 的显著变更。日期为实测/提交日期。

## 2.3.7 — 2026-12-24

### 会话档案适配 bx-17 图形下载

- `session-archive.sh export/show` 同时接受 `objects/session-<id>` 与当前的裸 `objects/<id>`；图形入口下载不再因命名差异失败。
- `dsh-workbench-box` 加「会话档案」list → select → download 小范围验证（插件侧）。

## 2.3.6 — 2026-12-20

### 技术债包收口

- **检查器门**：`rdsh plugin check` 无目标、`rdsh module check` 0 个外部模组现在明确返回 1（零检查不得报绿）；doctor/selfcheck 原有计数守卫保留；两个冒烟加入零检查负样本。
- **stop/restart 收敛**：`rdsh-restart.sh` 停旧实例改为调用 `rdsh stop --port --timeout`，不再维护第二套 kill/wait/pnpm 清理；`--no-detach` 在 DSH 会话内拒绝（避免停不完就起新实例）。
- 全量冒烟 25；`selfupdate` 25；CI 复验。

## 2.3.5 — 2026-12-20

### CI 修复

- 修复 `tools/plugin-build-record.sh --help` 无输出/非 0，恢复 CI 的 --help 冒烟；版本 2.3.5。

## 2.3.4 — 2026-12-20

### 构建记录（技术债包）

- 新增 `tools/plugin-build-record.sh`：构建脚本结束时写 `<plugin>/.build-record.json`（源码位置、builtAt、checksum）。
- `plugin-sync` 优先按构建记录 `builtAt` 判断方向；记录缺失/校验和不符才回退 mtime，并明确提示。
- `tools/publish.sh` 白名单纳入 helper；新增 `tools/smoke-plugin-sync.sh`（10 通过）；全量 25 冒烟。

## 2.3.3 — 2026-12-17

### 修复

- `migrate.sh` 选到 `profile` 项的 `--dry-run` 不再提前 `mkdir` 目标 home（agent 开工前遗留的零写入 bug；2.3.2 只让目标 home 由步骤 3 在真迁移创建）。
- 澄清：`--dry-run` 对 profile 项也严格零写入；真迁移才创建目标 profile/home。

## 2.3.2 — 2026-12-17

### 迁移收口

- `migrate.sh` 新增目标 profile 修复：复制 `created-plugins`、把 `link:` 从源检出/源 home 改写到目标，并执行 `pnpm install --no-frozen-lockfile`（`--no-profile-install` 可关）。
- `migrate.sh` 新增**启动冒烟**（默认开，`--no-boot-smoke` 可关）：迁移后在临时端口启动目标，检查 `required plugin` / `启动失败` / `did not import`；失败即硬停，`--force` 才能接受。
- `-a/--all` 且会话策略默认 none 时，plan 顶部明确提示「会话是否搬由 --sessions 决定」。
- `migrate.sh` 版本 2.3.2；冒烟与 selfupdate 覆盖。

## 2.3.1 — 2026-12-16

### 修复

- `migrate.sh` 支持 `rdsh ls` 序号（如 `rdsh migrate 1 2`），不再把纯数字当版本片段多命中。
- `migrate.sh --dry-run` 在目标 home 尚未创建时跳过 `settings carry`，不再打红误报（真迁移仍会建好 home 后执行）。

## 2.3.0 — 2026-12-13

> 主题：**命令体验**（用户《rdsh命令体验改进》回执）。

### 变更

- `rdsh cd <目标>` 默认**进入目标目录的子 shell**（等价于 `cd` 到那里；`exit` 返回）；
  脚本/`$(...)` 用 `--print` 只打印绝对路径；`--manage` 同样默认进入，`--print` 打印部署目录。
- `current` 固定为 `rdsh list` 的**序号 1**；未指定目标时默认 current：
  `start/stop/data/install/uninstall/exec/logs/cd --print` 等。
- `stop` 未指定目标时停 current 的实例（没有 current 实例才退回端口最大）。
- `rdsh help` 改为“主命令 + 别名 + 一句话说明 + 一行用法”；`rdsh help ls` 会解析到 `list`，
  `rdsh help help` 不再显示空命令；模组页也带命令说明。
- `fetch` 增加短参数 `-t/-g/-F/-i/-D/-R/-d`，支持组合短旗标（`-ar`、`-Ar`）与 `-n5`。
- 版本 2.2.1 → 2.3.0；冒烟 `smoke-cd` 19/19，全量 24 份通过。

## 2.2.1 — 2026-12-08

> 主题：**索引缓存改为“有缓存即用”**（人工测试时 `rdsh search` 断网卡 70s）。

- `rdsh index` / `rdsh search`：远端索引有缓存就直接用，不再每次按 TTL 联网；
  `--refresh` 才强制刷新。断网/峰时从约 70s 降到 0.4s。
- 版本 2.2.0 → 2.2.1。

## 2.2.0 — 2026-12-08

> 主题：**精简命令 + 默认全渠道 + 安装不再默认 dry-run**（按人工测试回执）。

### 变更

- `rdsh fetch --list` 默认显示**全部渠道**（alpha/rc/stable 有什么显示什么）；
  `-r/--rc`、`-A/--alpha` 才过滤；去掉 `--stable`/`--all-channels`。
- `rdsh fetch` 本身即可列举（不必再敲 `--list`）；纯数字参数当条数：
  `rdsh fetch`、`rdsh fetch 5`、`rdsh fetch rc 3`、`rdsh fetch alpha 3`、`rdsh fetch -a`。
- 短选项：`-n/--limit`、`-a/--all`、`-r/--rc`、`-A/--alpha`；长选项仍兼容。
- 新增顶层简写 `rdsh index [N]` 与 `rdsh search <关键词>`（等价 `rdsh module index/search`）。
- `rdsh module index` 支持位置条数（`rdsh index 5`）；多索引源按 `id@version` 去重（同一条不再显示两遍）。
- **`rdsh module install` 默认直接安装**，`--dry-run` 才只出计划；`--yes` 仍接受但不再需要。
- 版本 2.1.0 → 2.2.0；`smoke-fetch` 与 `smoke-module` 同步更新。

## 2.1.0 — 2026-12-08

> 主题：**可下载清单的显示规则**（fetch / module index / module search）。

### 变更

- `rdsh fetch --list` 默认只显示**最近 20 个**版本；`--limit N` / `--all` 查看更多。
- 渠道过滤：默认 **alpha + rc**；`--rc` / `--alpha` / `--stable` 单选，
  `--all-channels` 含稳定版；`--limit=7` 与 `--limit 7` 两种写法都接受。
- `rdsh module index` 与 `rdsh module search` 同样默认最近 20 条，支持 `--limit N` / `--all`；
  `--json` 仍返回完整索引（不受显示窗口影响）。
- 版本号 2.0.0 → 2.1.0；`rdsh fetch --help` 补齐。
- 新增 `tools/smoke-fetch.sh` 12 项；`tools/smoke-module.sh` 增加到 15 项（含索引窗口）。

## 2.0.0 — 2026-12-08

> 主题：**模块化**。主脚本只作加载器；功能全部拆成模组；新增网络模组索引与兼容性矩阵。

### 变更

- `Rdsh.sh` 从 6147 行单体缩为加载器（bootstrap → `modules/00-runtime.sh` → `rdsh_boot`）；
  根解析、日志、清单、派发、版本比较都在运行时模组里。
- 新增 `modules/*.sh` 共 27 个内置模组 + 1 个运行时（`kind=shell`，iface 2），文件头带清单：
  `id/kind/version/iface/summary/command/rdsh/dsh`。命令 → 模组只认清单，不再有 `RD_CMDS` 第二份表。
- 新增 **外部模组**（`kind=exec`）：装在 `$BASE/.dsh-suite/modules/<id>/<ver>/`，
  `current` 符号链接 + `module.json`；运行时只 `exec`、不 `source`。
- 新增 `rdsh module list|index|search|sources|install|remove|check`：
  - 索引源：`RDSH_MODULE_INDEXES` / `~/.config/rdsh/module-sources` / 官方默认源；
  - 安装默认 dry-run，`--yes` 才落盘；`sha256` 与 `size` 双校验；网络只允许 `exec`；
  - 移除整体进回收站；`check` 校验哈希/接口/依赖（`--deep` 才执行 `--manifest`）。
- 新增 `rdsh compat [--json]`：模组 iface、rdsh 要求、已装 DSH 版本范围矩阵；退出码 0/1/2。
- 新增 `rdsh version`；`rdsh help` 改为从清单生成（含契约多词子命令与常用子命令）。
- 新增官方 `index.json`（schema=1），先收录 `x-rdsh-dvd` / `x-rdsh-migrate` / `x-session-archive`。
- `rdsh selfupdate` 的本体清单纳入 `modules/*.sh` 与 `index.json`；`bootstrap.sh` 同样随本体复制。
- `migrate.sh` 的 `AUTHOR_ASSETS` 读取兼容 1.x（Rdsh.sh）与 2.x（modules/）。
- 旧 `plugins.d/` 能力（iface=1）保持兼容；`rdsh selfcheck` 同时校验清单/处理器/转发目标/契约/旧插件接口。

### 决策

- **网络模组只允许 `exec`**：远程 shell 不 `source` 进主进程；要支持 shell 网络模组，先有签名/沙箱。
- **内置模组全量载入**：换"模组间可自由调用、行为与 1.x 一致"；代价是函数全局共享与启动解析开销。
- **安装/删除默认计划**：写盘默认 dry-run；删除一律进回收站。

### 验证

- `tools/smoke-module.sh` 13/13（加载器/帮助/自检/索引/安装/派发/哈希不符/网络 shell 拒绝/缺 modules/iface 不符）；
- 全量冒烟：backup-restore 42、base-guard 14、bootstrap 54、bridge 20、cd 18、docs 9、doctor 16、
  du 33、dvd 22、entry 21、migrate 16、numbering 27、plugin、port-owner、rename 43、retire 39、
  roots 16、scan、settings 29、state 47、uninstall 18、wake —— 全部 0 失败（2026-12-08 本机）。

## 1.0.7 — 2026-11-05

> 主题：**附属能力入库**（`plugins.d/` 进主仓库，不再另开 rdsh-plugins 仓）。

### 变更

- `plugins.d/` 纳入主仓库：`rdsh-dvd.py`（DVD±R/RW 刻录）、`rdsh-migrate.sh`（迁移前门）、
  `session-archive.sh`（会话档案库）、`README.md`。
- `rdsh selfupdate` 的本体清单（`self_scripts` / `self_backup` / `self_install`）纳入 `plugins.d/*`，
  部署目录与仓库同步；`tools/publish.sh` 白名单同样加入。
- CI 新增 `smoke-dvd`（22 项）与 `smoke-migrate`（16 项）——此前因仓库缺外部能力文件而无法跑。
- `session-archive.sh` 文件头示例去掉机器绝对路径（隐私守卫 W2 → 0）。

### 验证

- `smoke-dvd` 22/0；`smoke-migrate` 16/0；全量 CI 冒烟全绿；隐私守卫 63 文件 error 0 / warn 0。

## 1.0.6 — 2026-11-05

> 主题：**三份清单收敛成一张命令表**（P1 最后一项）。

### 变更

- 新增 `RD_CMDS` 命令表（`名字|别名…|处理器`，处理器为 `fn:<函数>` 或 `fwd:<脚本>`），
  作为**派发的唯一真源**；`main` 改为查表派发（删掉手写 case）。
- `rdsh selfcheck` 改为由命令表驱动：校验
  ①每个处理器/转发目标存在；②每个主名都写进了 help；③契约表首词能派发；
  并打印三份清单条数。契约仍是"能力视图"（粒度更细，如 `wake add`），单独维护但受校验。
- 帮助散文仍是手写文档（用户可读），不再作为机器真源；改命令只需改表 + 散文。

### 验证

- `selfcheck` 通过（help 35 / 命令表 43 / 契约 17）；
- 21 份冒烟（含 smoke-migrate/dvd）全 0 失败；干净副本模拟 CI 全绿。

## 1.0.5 — 2026-11-05

> 主题：**根解析收成一份共享库**（P1），附属脚本不再各抄一套。

### 变更

- 新增 `tools/lib-roots.sh`：BASE 与各派生根的**唯一共享实现**
  （优先级 `BASE_OVERRIDE` > `RDSH_BASE` > 配置文件 > 默认；含经典 `$BASE/dsh` 回退与
  脚本自身目录的可移植回退）。
- `doctor.sh` / `migrate.sh` / `plugin-sync.sh` / `rdsh-restart.sh` / `patch-manager.sh`
  改用共享库，删掉各自重复的 ~20 行解析块。
- 主脚本 `Rdsh.sh` 新增 `rdsh_export_roots`，转发附属脚本前 export 已解析的根（子进程不必再解析）。
- `tools/publish.sh` 白名单加入 `tools/lib-roots.sh`。
- 新冒烟 `tools/smoke-roots.sh`（16 项：配置/环境覆盖/经典回退/可移植回退/与
  `rdsh base --print-paths` 逐项一致/5 个脚本确实在用共享库）。

### 验证

- `smoke-roots` **16/0**；全量 19 份 CI 冒烟（隔离 HOME）全 0 失败；
- `bash -n` 全过；隐私守卫 0 warn；shellcheck `-S error` 0 条。

## 1.0.4 — 2026-11-05

> 主题：**外部能力的脚手架与自检**（`rdsh plugin new/check/ls`）。

### 新增

- **`rdsh plugin new <名> [.sh|.py]`**：在 `$RDSH_PLUGINS_DIR` 生成**可跑的最小骨架**
  （`--manifest` 输出 `iface=1` + 一行 `x-<名>|...` 6 字段；`--help`；未知参数非 0），
  写完即用 `sed` 把占位名替换成真名并 `chmod +x`。已存在则拒绝覆盖。
- **`rdsh plugin check [<文件>…]`**：校验外部能力——可执行、`--manifest` 有输出且 rc=0、
  `iface` 等于期望、每行正好 6 字段、id 带 `x-` 前缀、id 跨文件唯一；逐文件 OK/FAIL + 汇总。
- **`rdsh plugin ls`**：列出已装能力的 id / 子命令 / 风险 / 来源文件。
- 新冒烟 `tools/smoke-plugin.sh`（22 项，含 5 个必红负样本：5 字段 / 无 x- / 撞名 / 不可执行 / 空 manifest）。

### 验证

- `smoke-plugin` **22/0**；真机 `rdsh plugin check` 3/3 通过（dvd / migrate / archive）；
- 全套 CI 冒烟（隔离 HOME）全 0 失败；`selfcheck` 三份清单一致（help 33 / 派发 47 / 契约 17）。

## 1.0.3 — 2026-11-05

> 主题：**install 的反面**（`rdsh uninstall`）+ 插件维护单入口（`rdsh plugins`）。

### 新增

- **`rdsh uninstall <目标…> [--dry-run|--apply]`**：只把 `node_modules` 与 `.installed` 移进回收站
  （回到"未安装"态，可整体还原），**检出与数据 home 都不动**；默认只出计划（`--apply` 才动）；
  在跑的实例拒绝卸载。与 `rdsh retire`（五类足迹）语义分开；重装用 `rdsh install`。
- **`rdsh plugins [子命令…]`**：把插件维护包装成单入口（转发 `plugin-sync.sh`；权威副本 `$PLUGIN_ROOT`）。
- 新冒烟 `tools/smoke-uninstall.sh`（18 项：dry-run 不动文件 / apply 移走两样且检出数据完好 /
  回收站可还原 / 账本流水 / 幂等 / 在跑必拒 / `plugins` 转发）。

### 验证

- `smoke-uninstall` **18/0**；`selfcheck` 三份清单一致（help 32 / 派发 46 / 契约 17）；
- 全套 CI 冒烟（隔离 HOME）全 0 失败。

## 1.0.2 — 2026-11-01

> 主题：**端口归属不再两套口径**（9230 说"实例占用"、`stop 9230` 说"没有实例"）。

### 修复

- `rdsh start` 的端口占用检查此前拿 `proc_cwd`（进程目录）当"检出"报出去。dsh 0.2.1 起一个 web 进程会
  **额外监听 inspector/CDP 侧信道端口**（`experimental-inspector` 默认 **9230**，被占则顺延 9231…），
  于是侧信道被报成"运行中的另一版本/检出"，而 `rdsh stop` 查实例表又说"没有这个实例"——同一端口两套口径。
- 新增唯一判据 `port_instance_identity`（`instance:<端口>` / `side:<实例端口>` / `dsh-web:<pid>` / `other`）
  与唯一人话 `port_owner_desc`，`cmd_start` 的计划与 `launch_entry` 的硬门都改用它：
  - **侧信道** → `实例 3080 的 inspector/CDP 侧信道（同一 pid …；该实例的检出：…）—— 它不是独立实例，换端口别用 9230`
  - **实例端口** → `已运行的实例（端口 3080，pid …）`
  - **非 dsh 进程** → `非 dsh 进程（pid …，cmd：…）`，不再伪造"检出"
- **归属校验前置**：注册表里 pid 对得上但并非 dsh web 的进程，不再被当成实例（同 `is_dsh_web_pid` 口径）。
- 诚实边界（未改）：为兼容旧实例，`rdsh stop <端口>` 仍只认**实例表**里的端口；侧信道端口要停，
  报错会明确指向真正的实例端口（`rdsh stop --port 3080`）。

### 验证

- 新冒烟 `tools/smoke-port-owner.sh`：**13/0**（真子进程夹具 `tools/fixtures/fake-dsh-web.c`，
  argv 改写成 `bin.ts web` + 同时监听两端口；覆盖侧信道/实例/非 dsh 进程/遇到占用 fail-fast 四类）。
- 全量 14 份冒烟：隔离 HOME 与真实 HOME **全 0 失败**；`bash -n` 全过、`shellcheck -S error` 0 条。
- 真机现场复验：`rdsh 2 --port 9230 --dry-run` 现在输出"实例 3080 的侧信道…"，不再说"运行中检出：另一版本"。

## 1.0.1 — 2026-10-12

> 主题：**归档区默认不重绑**（用户拍板）+ `--repoint` 的诚实边界。

### 变更

- **`rdsh base` 搬迁/重绑时，归档区（`backup/`、`trash/` 里的历史副本）默认不再重绑**。理由（用户原话：「**断了又怎样**」）：归档区**不是运行时依赖**，断链不影响任何当前功能；而快照是**证据**，改了就不再是"当时的样子"。真要修复应在**恢复那一刻**做（那时才知道目标根）。
  需要旧行为时显式打开：`RDSH_REBIND_ARCHIVE=1`。
- 新增诚实边界（写进 `--help`）：**`--repoint <旧> <新>` 只做前缀替换**，适用于"布局没变、只换根"；若布局同时变过（例：`dsh-plugins/` → `.dsh-suite/plugins/`、`dsh/` → `rdsh/`），必须改用逐条映射，否则会把引用改成**新的死链**（2026-10-12 真机清理 15 处历史残留时踩到：纯前缀替换会写出 `$BASE/dsh-plugins/…` 这种不存在的路径）。

### 验证

- 冒烟：`smoke-state` **47/0**、`smoke-doctor` **18/0**（与 0.9.3 基线一致）；
- 隔离验收（`rdsh-改根自动跟上/t-base-move.sh`）：**52/52**（两条"归档区也重绑"的断言已按新契约改为"归档区保持原样"，并注明理由）。

## 1.0.0 — 2026-10-12

> 主题：**布局收敛成一个旋钮**（搬机不再靠手工配十个根）+ 三处"静默失败"的修复 + 文档对齐。
> 用户 2026-10-11/12 定：**往后按 1.x 发布**；本版含**破坏性变更**（默认根位置），老布局靠显式配置与回退兼容。

### 破坏性变更（务必看）

- **默认根全部收敛到 `$BASE/.dsh-suite/*`**，检出根默认 **`$BASE/rdsh`**（`MANAGE_ROOT`；经典 `$BASE/dsh` 自动回退）：
  `DATA_ROOT=$BASE/.dsh-suite/data`、`BACKUP_ROOT=…/backup`、`SHARED_ROOT=…/shared`、`LOG_DIR=…/logs`、
  `PLUGIN_ROOT=…/plugins`、`PATCHES=…/patches`。
  **同一份默认值此前被复制在 6 个脚本里**（`Rdsh.sh` + `doctor.sh`/`plugin-sync.sh`/`migrate.sh`/`patch-manager.sh`/`rdsh-restart.sh`），本次一并统一。
  ⇒ 好处：配置文件可以只留一行 `BASE=`，`rdsh base <新路径>` **才真正能搬动整棵树**（此前显式根会盖住 BASE）。
  ⇒ 兼容：老安装显式写了根键的**不受影响**；只写 `BASE` 的会把数据根指到新默认位置（首次升级请核 `rdsh base` 与 `rdsh doctor`）。

### 新增

- **`rdsh run/start` 专用退出码 3**：**0** 全部确认就绪 / **1** 有实例没起来（投递失败、端口被占）/ **3** 已投递但未在 `--timeout` 内**确认就绪**（单元仍在后台跑 → `rdsh status` 确认）。此前"没确认"与"真的没成"共用 1，调用方无法分辨；命令契约仍是"确认就绪才算成功"，**没有**降级成 0。
- **`bootstrap.sh`：未指定位置就问一句**（仅交互终端；`--yes/-y` 跳过；非终端保持原行为），默认检出位置改为 `$BASE/rdsh`。
- **`docs/能力与命令总表.md`**：按"能力 → 脚本 → 命令 → **定义** → **证据**"编排的速查表，并给每脚本一节（功能/命令/边界）。
- README 增《退出码》一节（按命令族）与新人引导句（"只想跑一个 dsh 就用 `pnpm dlx`"）。

### 修复（都是"静默失败"）

- **`publish.sh` 的隐私守卫被静默跳过**：`SCAN` 在参数解析**之前**就用默认源算路径，于是 `--from` 换了源、守卫路径没换 → 找不到守卫就"未扫描"。已把 `SCAN` 解析挪到源定下来之后；现在**发布前必扫**。
- **`publish.sh` 默认源写死 `~/Mapp/dsh`**：改为从 rdsh 的 `BASE` 推导（env → 配置文件 → 历史默认，`rdsh`/`dsh` 双布局回退）。
- **`rdsh-restart.sh` 的飞轮兜底静默失败**：投递 systemd 单元后不再"就当成功"，而是**判定结果**——失败就在重启日志里明说（附 journal 末行）、提示"在 Web 里手动继续"并**保留台账**。
- **`plugin-prefs`/`reboot` 等旧文案里的死路径**（`~/Mapp/.dsh-logs` 等）与 `应急启动.md` 整篇重写：路径一律从 `BASE` 推导。

### 新增（改根＝自动跟上，多根切换）

- **`rdsh base <新根>` 默认＝自动跟上**：计划 → 确认（有 tty 才问；`--yes`/非交互直接执行）→ 建骨架 → **幂等**搬迁 11 个根 → 全盘按前缀重绑（软链 / `versions.kv` 的 dir·data / `.map` / 实例注册表 / `.installed` / 应急启动.md / `dsh*.desktop` / 入口链）→ 6 条资产链自愈 → 改配置（先备份）→ **自检** → 留**还原清单 + 还原脚本**（每次落 `<新state>/base-move-<ts>.md` + `.restore.sh`）。
  动机（用户 2026-10-12）：「**有人可能拿 rdsh 管理多个根？旋钮要灵，需底层跟进**」「改根时自动跟上——这也是常见操作」。
- **`rdsh base --set`**＝只改指向的老行为（**多根切换**用它，不搬东西）；**`rdsh base --json` / `--print-paths`**＝机器可读出口（13 个键 / `KEY=%q` 供 `eval`）——**本工具即唯一真源**，脚本/测试/插件不再各自写死布局。
- **`rdsh base --residue <旧根>`**＝零残留扫描（活跃区 vs 归档区分开计数，只追加的历史流水不算活引用）；**`rdsh base --repoint <旧> <新>`**＝纯重绑。
- 拒绝场景（宁可少做）：有逐项覆盖（`RDSH_*_ROOT` / 配置显式根）时**拒绝**自动搬迁，只能用 `--set`；新根已是另一个根时拒绝合并，只认同一旧根的 `.inprogress.md` 续跑标记。

### 修复

- **`doctor.sh` 日志权限判据**：原来无条件警告"日志目录权限非 700"，而**空目录 755 不含任何 token** —— 造成隔离夹具下"健康环境"恒报假警。现改为**有日志文件才 warn、空目录记 info**（负样本已验：755 + 1 个日志文件 → 仍 warn）。
- **冒烟夹具改为"从工具推导"**：`tools/smoke-*.sh` 不再写死 `$BASE/dsh`、`$BASE/.dsh-*`，改为 `eval "$(rdsh base --print-paths)"` —— 布局约定再变，测试自动跟上（这正是本次 CI 变红的根因）。

### 变更（配套）

- `plugins.d/session-archive.sh`：归档落点改 `$BASE/sessionsD/sessions`（与 `coldD` **并列**，同属冷数据）；`inject` 新建工作区条目改为**照真实注册表形状**写（`path/title/sessionIds/createdAt(ISO)/updatedAt(ISO)`，此前是 `createdAt:0` 且缺字段）。

## 0.9.3 — 2026-10-08

> 主题：**外部能力（插件接入点）** + 三处"静默失败"的修复。
> 用户要求把"rdsh 支持第三方插件接入"**正式搬上台面**（原话：「这既可以发展 rdsh 附属生态，也方便自己成长」）。

### 新增

- **外部能力机制**：`plugins.d/` 下的可执行文件自报家门（`--manifest`）即成为 rdsh 命令，并聚合进 `rdsh bridge --spec`；调用时主脚本**显式传环境**（`RDSH_*`），外部能力不必再自己解析根目录。文档见 `docs/外部能力.md`；参考实现 `plugins.d/session-archive.sh`。
  - 校验一律**报错不静默**：接口版本不符 / manifest 读不到或为空 / 能力行不是 6 字段 / **id 撞名**。
- **`rdsh selfcheck`**：三份命令清单（help 头块 / 派发 case / 契约表）的一致性自检 + 外部能力接口检查。
  - 判据刻意低噪声：`help` 有而派发没有（说明书撒谎）、契约有而派发没有（契约撒谎）报 **error**；"只给人用"未进契约的只汇总一行；**检查没干活时也报 error**（不许因为"没查到"而报绿）。

### 修复（都是"静默失败"）

- **`doctor` 的假绿**：原来靠数 `plugin-sync.sh --status` 输出里的 `⚠️` 判断插件一致性——脚本崩溃时没有 `⚠️`，计数为 0，于是报"各 home 与权威一致"。现在**看退出码、看有没有输出**，异常一律报 error 并说明"一致性无法判断"。
- **转发附属脚本没有存在性检查**：原来 `exec "$MANAGE_ROOT/x.sh"` 在脚本缺失时由 bash 裸报 `rc=127`，分不清是 rdsh 的问题还是环境的问题；现在统一走 `forward_script`，缺失/不可执行都给出 rdsh 风格的说明与排查建议。
- **文档表述**：把"蛋生鸡"这类对外部读者含义不清的说法统一改为"**自举安装**"（README / CHANGELOG / 架构 / 路线图 / bootstrap / publish / CI 共 7 处）。

### 一并发布的历史改动（原在本机未发布）

- `plugin-sync.sh`：**冻结声明**（`<home>/plugins/.frozen` 存在 = 该 home 的插件副本是"当时那一版"的凝固件，
  `--check/--sync` 跳过并在输出里说明；0.1.3-alpha.2 与 0.1.6-alpha.1 已声明冻结）+ 把 `contracts.json.bak-*`
  一并排除出"代码"比较。这两项是 2026-10-01 在本机做的，本次发布一并带出。

### 说明

- **契约版本仍是 1**，字段是**追加**（新增了 `selfcheck` 一条能力、外部能力可追加行），既有消费端不受影响（`tools/smoke-bridge.sh` 21/21 通过）。
- 已知未处理：`rdsh <拼错的子命令>` 仍会落到"启动某个目标"的兜底分支（历史行为，改动会牵连 `rdsh <版本>` 的用法，留待后续版本单独处理）。

## 0.9.2 — 2026-09-30

> 主题：**一个门面**（用户要求「rdsh 功能全部集成到一个门面，不要两个头，门面要可扩展」）。
> 写这批时又抓出门面一个**真缺陷**：契约给 write/destructive 装了安全默认（`--dry-run`），
> 而门面只会**追加**参数 → `--dry-run` 撤不掉 → `rdsh_backup`/`rdsh_restore`/`rdsh_restart` **永远只能干跑**。

### 新增

- **`rdsh restart --wake <提示词> --session <会话id>`**：重启前把"重启后继续做什么"写进唤醒台账
  （JSON 由 `jq` 生成，提示词含引号/换行也原样往返）——**门面一个工具即可驱动"重启 + 续转"**，不需要第二个插件表面。
- **`rdsh wake add|del`**：从"只读看台账"升级为可登记/可撤；`del` **移进回收站**（不 rm）；两者都支持 `--dry-run`。
- **门面 `live` 开关**（插件侧）：`live:true` 才去掉契约的安全默认；`destructive` 能力用 `live` 时必须 `confirm:true`
  —— 两层闸门（先想清楚、再动手），默认永远先给计划。
- `RDSH_NO_LIVE_INSTANCES=1`：隔离 `ss` 真相层的**测试缝**（隔离 BASE 的冒烟藏不住真机在跑实例，实测因此把台账写进真机 home 两次）。
- `tools/smoke-wake.sh`（**29 项断言**）：JSON 往返、账本回退、`restart --wake`、缺参拒绝、`del` 进回收站、dry-run、**真机台账目录前后逐项一致**。

### 修复

- **`bridge --spec --json` 转义**：契约文案里一个直引号就会产出**非法 JSON**（smoke-bridge 抓出，还连带拖挂 bootstrap 的 selfupdate）。
  生成器改用 `jq` 构造（字段里的引号/反斜杠/换行都被正确转义），手写契约再也炸不了 JSON。
- **`wake add/del` 补 `--dry-run`**：新能力标了 `write` 却没安全默认 → 被契约自检抓住（"write 必须默认只出计划"是 rdsh 的规矩，不能为过检查而绕过）。
- `restart` 归到"会加载 entries"的命令组（否则 `--wake <目标>` 解析不到目标）；`wake_home_for_target` 回退顺序改为
  **显式目标 → 账本 current → 在跑实例** 并打印来源（隔离环境里不会再漏进真机）。

### 作法（同步进文档）

- **agent 表面只在门面**：`reboot` 插件不再注册 `dsh_restart` 工具（改为**加载期配置** `exposeTool`，默认 false；
  在 `cordis.patch.yml` 的 reboot 条目加 `config: { exposeTool: true }` 可回退），只保留两件**必须进程内**的事：
  boot 时消费唤醒台账、用户命令 `/restart`（侧栏按钮依赖）。
- 加一个 rdsh 子命令**不用改插件**（契约驱动）——这就是"门面可扩展"。

## 0.9.1 — 2026-09-30

> 起因：用户指出「因为 rdsh 接管了 dsh，旧有的启动方式在这里失效了。我们在 rdsh 项目总是默认 rdsh 健全地存在，但实际可能不总是这样」——
> 当天真机就撞上：入口软链被误清，`rdsh` 命令与桌面图标一起消失。

### 新增

- **`rdsh doctor --only entry` —— 入口链自检**（第 3.5 维）：规范入口 `~/.local/bin/rdsh`（可解析/可执行）、
  `<检出>/rdsh`、桌面图标的 `Exec` 目标、入口目录是否在 PATH；**断哪条就给可直接复制的修复命令**。
  并把"PATH 实际解析到哪个 rdsh"作为信息级报告（可能有别的同名命令抢先）。
- **应急卡 `应急启动.md`**（机器上 `~/Mapp/dsh/应急启动.md` + 仓库 `docs/应急启动.md`，`bootstrap.sh` 完成时打印摘要）：
  纯文本、**不依赖 rdsh 可运行** —— ① 找数据 home 三条路（`rdsh base`／账本 `key` 列／`.installed` 的 `key=`）；
  ② 裸启动 `cd <检出> && DSH_HOME=<home> pnpm dsh web --port 3080` **并列出裸启动少做的四件事**；
  ③ 装回/修入口（`bootstrap.sh`、`ln -sfn`、`update-desktop-database`、`selfupdate`）；④ 症状→处置表。
- README 新增「rdsh 不在 / 坏了时」一节，口径改为：**rdsh 是便利层，不是唯一启动路径**。
- `tools/smoke-entry.sh`（**21 项断言**）：断链入口→error+修复命令、无入口→warn、坏图标 Exec→error、
  `<检出>/rdsh` 断链→warn、`--only entry` 不许 0 对象，以及**真机入口状态前后必须一致**（事故换来的硬约束）。

### 修复

- 入口检查原本用 `command -v rdsh`（PATH 查找）→ **真机那套总会把隔离夹具遮住**，断链永远测不到；
  改为**只查规范入口路径**，PATH 解析结果降为 info。

## 0.9.0 — 2026-09-30

> 起因：真机把检出 `deepseek-harness` 改名成 `deepseek-harness-dsh-0.1.7-rc.2`，触发两条链式故障
> （账本误判成"同版本第二份"铸出幻影编号 + 空数据 home；dsh 在 boot 时链进 home 的绝对路径全部断掉）。

### 新增

- **`rdsh state rebind <旧路径|键> <新路径> [--dry-run]`**：把账本身份重绑到新路径（不新建编号），
  顺带刷 `.installed` 回声、改实例注册表里指向旧路径的注解、记 journal。
- **`rdsh state rename <目标> [<新目录名>] [--apply]`**：**目录名规范化**一次改齐 —— `mv` 目录 +
  账本 `dir` + `.map` 的 `dir|` 行（按**数据 home 匹配**重写，不靠旧 base 名）+ 实例注册表 + journal；
  默认 **dry-run**；目标已存在（同级不能同名）→ **拒绝**；在跑实例会提示（改名对运行中进程安全，注解一并改）。
  规范名 = `deepseek-harness-dsh-<版本>` 或 `deepseek-harness-dsh-v<版本>`（官方源码包名，两者都认）。
- **改名自动识别**：`install` / `state --init` 遇到"键的 dir 不存在 + 本目录带着同一 `.installed` 身份"
  → 判定为改名并**重绑**，**不再铸幻影编号**（幻影会把下一次启动导向空数据 home，看起来像数据丢失）。
- **`rdsh doctor --fix-links [--apply]`**：断链**分类**（①挂回本 home 自己的检出 ②同版本兄弟目录 ③无法判定）
  → 逐条校验新目标存在 → **先写备份清单** `links-fix-<ts>/links.kv`（含逐条还原命令）→ 重指 → 复扫报数。
- `doctor` 断链**按 home 分组报数**并给出 `--fix-links` 提示（原来一次甩几百行路径没法用）。
- `tools/smoke-rename.sh`（**43 项断言**）+ CI 一步。

### 修复

- **`doctor` 维度耦合**：`ENTRIES` 只在 `dim_entries` 里加载，导致 `doctor --only links` 拿到空数组
  → "扫了 0 条软链"（全靠零对象守卫才没报成"一切正常"）。改为**派发前统一加载**，维度之间不许互相依赖副作用。
  冒烟新增断言：`--only links` 必须真的扫到对象。
- `doctor --fix-links` 的相对路径解析会拼出重复 `.pnpm` 段（先按 `/dsh/<检出>/` 切）
- `--fix-links` 的还原命令提示行把 `$o`/`$l` 当外层变量展开（`set -u` 直接报未绑定）→ 转义
- `--fix-links` 未计入"检查对象数"，会撞零对象守卫误报 error

### 真机修复记录（本次事故，人工执行 + 已固化）

- 账本 `0.1.7-rc.2` 的 `dir` 重绑到新路径；幻影行 `0.1.7-rc.2-2` 置 `retired` + 清 `dir`（编号保留不复用）
- `.map` 的幻影 `dir|` 行删除
- **453 条断链**（0.1.3 home 224 / 0.1.6 home 213 / 0.1.7 home 16）全部指向旧名 →
  备份清单 `links-fix-20260930-122910/links.kv` 后逐条重指 → 复扫 **0 断链**
- 备份：`versions.kv.bak-rename-fix-20260930-0925`、`.map.bak-rename-fix-20260930-0925`

## 0.8.1 — 2026-09-30

### 修复（真机事故：命令与桌面图标一起消失）

- **`bootstrap.sh` 会静默覆盖已存在的入口软链** → 现在**默认绝不覆盖**：已存在的软链或实文件一律不动并报出
  （`现有指向 X；要换加 --force`），入口没落成时以**退出码 4** 明确收尾（其余步骤照跑，让用户看到全貌）；
  `--force` 才替换。事故经过：`smoke-bootstrap` 第一版没隔离 `--bin-dir`（默认 `$HOME/.local/bin`），
  **在真机上把 `~/.local/bin/rdsh` 指到了临时目录**；随后又被当成"测试残留"收进回收站 ——
  于是 `rdsh` 命令消失、`dsh.desktop` 的 `Exec=~/.local/bin/rdsh` 失效（图标也就"不见了"）。
  入口已按文档记载的原形态重建（`~/.local/bin/rdsh` → `~/Mapp/dsh/Rdsh.sh`，并补 `<检出>/rdsh`）。
- **`trash restore --dry-run` 会改清单**：干跑路径仍往里追加了 `restored_at=`（真机那次追加了 3 行）。
  干跑**一个字节都不该写**。已修，并加了"dry-run 前后清单 md5 一致"的断言。

### 变更

- `tools/smoke-bootstrap.sh`（49 → **54 项**）：
  - `--bin-dir` 显式隔离到临时目录（这条缺了就会污染真机）；
  - 新增"已有外部软链 → 默认不动（rc=4）、`--force` 才替换"的断言；
  - 新增**真机 `~/.local/bin/rdsh` 状态前后必须一致**的强断言（把这次事故钉死）。

## 0.8.0 — 2026-09-30

### 新增

- **`bootstrap.sh` —— 自举安装入口**（新机器上还没有 rdsh 时用它；独立可跑，不依赖 Rdsh.sh 已就位）：
  七步 = 依赖自检（缺谁点名 + 安装命令，`--no-deps-check` 可放行）→ 取本体（clone 默认 SSH、失败自动试 HTTPS；已是 git 检出则 `pull --ff-only`；`--from <目录|tarball>` 支持离线）→ 建目录 → **写配置（只补缺键、绝不覆盖）** → 落入口软链 → 可选 `--with-dsh <版本>` → 三条只读命令验收。`--dry-run` 一个字节都不写；日志落 `<BASE>/.dsh-suite/logs/bootstrap-<ts>.log`。
- **`rdsh selfupdate`**：更新 rdsh **自己**。① 备份回滚点（`dsh-scripts-<ts>/` + `MD5SUMS`）② 校验新副本（语法 + 隐私守卫 + 冒烟，**都在源目录里跑、不碰本机**）③ **原子替换**（临时名 + `mv`，运行中的脚本靠 inode 续命）④ 失败**自动回滚**。校验不过**一个字节都不装**；`--quick` 只跑语法 + 守卫。
- `tools/smoke-bootstrap.sh`（**49 项断言**）+ CI 一步：含"坏副本必须拒绝安装且本机一字不改""冒烟不过也拒绝""`--from <备份目录>` 能回滚"。

### 修复（冒烟抓出）

- **`rdsh selfupdate` 被入口关卡挡住**：任何命令都要求"至少一个 dsh 检出"，于是**新机器上第一次就能用的自更新反而用不了** —— 加进免检出白名单。
- **bootstrap 建的目录与 rdsh 实际使用的路径不一致**：它建 `.dsh-suite/*`，而只写 `BASE` 的配置会让 rdsh 用旧的 `$BASE/.dsh-*` 默认值（建一处、用另一处）。改为显式写出全套 `.dsh-suite/` 根。
- `trash restore --dry-run` 的摘要说"还原完成" → 改为"计划还原 N 项（**未动任何文件**）"。
- **邮箱规则误报 VCS 地址**：排除用的前缀类 `[^A-Za-z0-9._%-]` 把 `-` 也否掉了，而 `${VAR:-git@host}` 里 `git@` 前面正是 `-` → 这条排除**永远匹配不上**，git 地址天天报 W3。去掉 `-` 后公开仓重新干净（并加了正/负两条回归断言：VCS 地址不报、真邮箱必报）。
- `bootstrap.sh` 的数组展开 `${HINT[$c]}` 缺花括号（shellcheck SC1087）→ `${HINT[${c}]}`。
- 依赖自检的版本探测用了 `| head -1 ||`：`pipefail` 下 `head` 早退让上游吃 SIGPIPE、管道非零，于是**多打印一行 `-`**。改用 `sed -n '1p'`。

## 0.7.0 — 2026-09-30

### 新增

- **`rdsh bridge --spec [--json]` —— 门面契约**（作法落地：功能靠脚本，界面靠插件）：
  - rdsh **声明**能力清单（id / 子命令 / 参数 / **风险等级** / **默认参数** / 简介），插件只做**注册器**；加子命令不用改插件。
  - `write` 能力默认带 `--dry-run`、`destructive` 默认只出计划或 `--dry-run` —— **门面不替用户改默认**。
  - 清单自检：行字段数不对直接 `die`（参数里混入分隔符会静默错位，本文件就踩过）。
- **`rdsh restart [<目标>] [--dry-run] [--probe] …`**：重启的统一入口（转发 `rdsh-restart.sh`）。顺手解决一个真实体验问题：在 systemd 托管的 dsh 里，脚本按设计把输出写日志文件、stdout 静默 —— 入口现在**显式指定日志路径并把尾部路出来**。
- **`rdsh wake ls|show <会话id>`**：只读查看"唤醒台账"（重启后要续转哪些会话）。
- `trash restore --dry-run`（写操作补齐干跑）。
- `tools/smoke-bridge.sh`（20 项断言）+ CI 一步；其中"真机 `restart --dry-run` 后端口 owner 的 PID 一字不变"是最硬的一条。

### 变更

- `docs/架构.md` 新增 §14.1「作法：功能靠脚本，界面靠插件」+ 重叠插件处置表。

## 0.6.0 — 2026-09-30

### 新增

- **`rdsh settings show|keys|carry|register` —— settings.yaml 的携带与登记**：
  - **明确不做稳定根软链**：顶层键随版本 schema 变（实测 `0.1.3-alpha.2` 8 个键、`0.1.6-alpha.1` 12 个），共享一份会让新版本读到不认识的键、旧版本读到缺失的键。
  - `carry` 是 **schema 感知合并**：**同名键取源值**（用户的选择）/ **目标独有键保留**（新 schema 自己的）/ **源独有键附带并告警**（放在带标记的块里，说明可能被忽略）；旧文件先进回收站（可还原）；`--dry-run` 逐键列出将发生的变化。
  - **账本登记**：新增 `settings`（路径）与 `settings_sha`（短指纹）两个字段（写入时自动升级 kv 表头，doctor 靠表头解析列号）；检出内 `.installed` 回声同步带上。
  - `settings show` 报"与账本一致 / 与账本不符（账本记 X）"—— 漂移一眼可见。
- `migrate.sh` 新增 **4.5 步**：自动调用 `settings carry`（`--dry-run` 时预演）。
- `doctor` 新增：账本登记的 settings 文件不存在（warn）/ 指纹漂移（info）。
- `tools/smoke-settings.sh`（29 项断言）+ CI 一步。

### 修复（冒烟抓出）

- **`local -a x` 只是声明**：`set -u` 下 `${#x[@]}` 仍报"未绑定变量"——`settings carry` 因此在两份文件都存在时直接报错退出。必须显式 `local -a x=()`。
- `state --init` 播种时没有登记 settings（只有 `install` 路径登记）→ `settings show` 看不到指纹。
- dry-run 的逐键差异原来比较"块的第一行"（就是键名本身）→ 永远相等、永远不打印；改为多行块说"内容不同（N 行 → M 行）"、单行块才显示 `旧 → 新`。

## 0.5.3 — 2026-09-29

### 新增

- **同版本共存编号（`-2` 次号）**：
  - **对象键** `版本` / `版本-2` / `版本-3`…，**全链一致**：检出目录名、数据目录、`list` 显示名、账本键、快照目录名。
  - **数据 home 自动分开**（`$DATA_ROOT/<键>` + `.map` 的 `dir|` 行）—— 否则两份会写同一个 `DSH_HOME`（互相写 `workspace.json`/`settings`）。
  - **身份一经分配就不变、不压缩、不重用**（含已 `retired` 的墓碑）；扫重覆盖 `state --init` / `install` / `add` / `fetch` 四个入口。
  - **快照按对象键归档**（此前按版本号 → 同版本两份的备份会混在一起）。
  - 匹配规则：**先全名精确**（含次号），片段命中多份则报错并列出各次号 —— 不替用户选。
  - `doctor` 新增"同版本多份"告警与"数据 home 撞车"错误。
- `tools/smoke-numbering.sh`（27 项断言）+ CI 一步。

### 修复（冒烟抓出）

- **`entry_ver` 是 `printf '%s'`（无换行）**，把它放进 `for` 循环会把所有版本号**拼成一行** → `sort | uniq -d` 永远为空 → doctor 的"同版本多份"检查**静默失效**。
- `state --init` 把"键已有行"当成"本检出已登记"（没比 `dir`）→ 同版本第二份被直接跳过，次号分配分支永远走不到；且登记时 `data` 用了**登记前**的 `ENTRIES` 缓存，写进了首份的 home。
- `sort_entries` 在**同版本多份**时排序不确定（主键相同），导致"谁先拿到裸版本号"随机 → 改为「版本倒序 + 检出目录名升序」的确定序。
- `adopt_and_entry`（`add` 的路径）数据 home 写死 `$DATA_ROOT/<版本>`，没走键 → 同版本第二份会与首份共用 home。

## 0.5.2 — 2026-09-29

### 新增

- **`rdsh retire [<目标…>] [--plan|--apply] [--force]` —— 退役**（把"删一个版本"从高风险手工操作变成逐项清点）：
  - **五类足迹**逐一清点：① 检出 ② 数据 home ③ home 内插件链（`profiles/node_modules/@deepseek-ai/*`，随 home 走）④ **指向①②的外部软链**（扫描范围明说：数据根 / 注册表 / 稳定根 / `~/.local/bin`）⑤ 日志 / 实例注册表 / `.map` 行 / 账本角色。
  - **默认只出计划**（`--apply` 才动）；①②④ **整体挪进同一个回收条目**，清单里有逐项还原命令 → `rdsh trash restore` 可整份还原。
  - **守卫**：正在运行（给停车命令）／是回退基线（`--force` 并写明"回退只能靠 fetch + 快照恢复"的后果）／退役后没有别的**可启动**版本（`--force`）——三种情况都先拒绝。
  - **收尾**：`.map` 删掉指向它的行、过期注册表注解退休、账本角色 → `retired` + 流水留墓碑（含退役原因，`--force` 放行基线也记档）、重新生成基线视图、`doctor --only links` 扫断链。
  - 无目标时列出账本里 `role=retire-candidate` 的候选。
- `tools/smoke-retire.sh`（39 项断言）+ CI 一步：验"计划不动东西""五类同一条目""不留断链""整份还原""三种守卫""真机未动"。

### 修复（冒烟抓出）

- **`grep -c` 输出 `0` 却退 1**，后面接的 `|| echo 0` 于是追加了第二个 `0` → 变量成了两行 → `$((n-m))` 算术崩溃 → **退役在中途静默中止**（足迹已挪走，但账本/流水都没写）。同类写法全项目审计并改掉。
- **`trash restore` 用 `[ -e ]` 判断软链**：断链的软链 `-e` 为假 → 永远还原不了（而退役收走的正是这种链）。改用 `-e` **或 `-L`**。
- `retire` 的"最后一版可启动版本"判据过窄：`baseline` 与 `retire-candidate` 都还能 `rdsh start`，不该只算 `current/installed`。

## 0.5.1 — 2026-09-29

### 新增

- **`scan-secrets.sh` + `rdsh scan` —— 隐私守卫**（把"担心泄漏"从记性变成机制）：
  - **error 级**：私钥头（`PRIVATE KEY`）、已知令牌形态（`sk-` / `ghp_` / `github_pat_` / `xox?-` / `AKIA…` / `AIza…` / JWT）、凭据文件名（`.credentials.yaml` 等）、会话数据路径（`sessions/` `storages/` `.anonymous-user-id` `profiles/`）。
  - **warn 级**：赋值型密钥（`PASSWORD=…`、`SECRET:` 等，大小写不敏感）、绝对家目录路径、邮箱地址、单文件超过 `--max-file-mb`（默认 5）。
  - 三种模式：`--path <目录>` / `--staged [--repo <dir>]`（**扫 git 索引**里将要提交的内容）/ `--files <文件>…`；`--json`、`--quiet`、`--strict`、`--all`。
  - **报告不回显敏感值**（只给规则 + 文件:行 + 命中长度）——否则守卫自己就是二次泄漏。
  - **零扫描报 error**（与 `doctor` 同一条纪律）；`--staged` 空索引算正常状态（rc=0）。
  - **全程只读**：不建临时文件（把待提交内容复制到 /tmp 本身就是泄漏面）。
- **`tools/smoke-scan.sh`（40 项断言）**：每条规则的正样本、**不回显敏感值**、占位/掩码不报噪声、零扫描、`--staged` 只扫索引、`--json`、**全程只读**、以及"公开仓不得有 error"。
- CI 新增 `privacy-scan` 作业（扫整个仓库，error 级阻塞）+ 隐私守卫规则冒烟步。

### 变更

- `tools/publish.sh`：`--stage` **搬运之前**先扫白名单文件，error 直接中止；`--check` 一致时额外扫整个仓库，有 error 返回 2。守卫位置「仓库优先、本机副本兜底」（首次发布时仓库里还没有它）。
- 「我的 dsh」的 `scripts/backup.sh --commit`：提交前扫**索引**内容；找不到守卫即**拒绝提交**（唯一出口是显式 `--no-scan`）。

### 修复（冒烟抓出）

- **`--path` 模式下内容规则一条都没跑**：`find` 给的是相对扫描根的路径，而 `content_of` 用当前 CWD 去 `cat` → 全部读空，只剩文件名规则生效。**表现是"扫了 24 个文件 → 干净"的假绿**（正是本工具要防的那类错误，却栽在自己身上）。修法：`real_path()` 在 path 模式补上扫描根。
- `grep -nE "-----BEGIN …"` 被 grep 当成**选项**解析 → 私钥规则永远不命中。改用 `grep -e`。
- 占位过滤器（`example` 等）把 `admin@example.org` 整行滤掉 → 邮箱规则单独一套排除，且该规则不再套用通用占位过滤。
- 赋值型密钥规则大小写敏感 → `password:` 漏报。改为 `-i`。
- 冒烟夹具**自指**：测试文件里写着完整假令牌，守卫扫到自己就报 error。改为运行期片段拼装（不给仓库加豁免名单 —— 那等于给真泄漏留后门）。

## 0.5.0 — 2026-09-29

### 新增

- **`rdsh backup` 重做**：数据 home 与状态账本的**本地**快照。
  - `--snapshot`：`rsync -a --link-dest=<上一份>` 增量 —— 未变化的文件是**硬链接**，只存变化（实测：3 份 263M 的数据 home 快照合计只占 265M，全量副本要 789M；单轮实际新增 2.1M）。
  - 每份快照带 `MANIFEST.kv`（版本/来源/模式/`link_dest`/文件数/体积/**`added_kb`（实际新增）**）。
  - `--verify` 核查**内部一致性**：文件数与清单一致、全部可读、**没有文件比 MANIFEST 还新**（定稿后被就地改动的证据）。
  - `--keep N` 保留策略：超出的快照**挪进回收站**（可还原），不 `rm`。
  - `--state` 快照状态账本（按用户裁定：state 只本地备份，不进任何仓库）；`--all` 对全部版本逐一快照；`--list` 列出快照账本。
  - 同一秒内连做两次快照不再撞目录名（自动加序号）。
- **`rdsh restore`**：三类来源 × 七种资产类型。
  - 来源：**本地快照**、**本地克隆**（`--from <目录>`）、**远端仓库**（`--from git:<URL>`，clone 到本地再恢复）。
  - 类型：`data` / `state` / `plugins` / `patches` / `shared` / `presets` / `config`；`--file` 可只恢复单个文件。
  - **隐私分界**：`data`/`state` **只认本地源**，`--from git:…` 一律拒绝并说明理由；`data` 恢复时 `.credentials.yaml` **默认跳过**（`--with-creds` 才带）。
  - **记忆三库按条目追加**（`lessons.md`/`facts.md`/`backlog.md` 是 append-only 语义）：`--merge` 只补目标缺的 `##` 块，并留 `.old-copy` 供对照。
  - 覆盖前把既有目标整体**挪进回收站**（逐项还原命令在清单里）；`--diff` 只看差异；没有 `--yes` 只预览；收尾自动调 `doctor`（`--no-doctor` 可关）。
- `tools/smoke-backup-restore.sh`（42 项断言）+ CI 一步：比 **inode** 证硬链接、比"版本目录 `du` 差"证省空间、验篡改检出、验只读/隐私/合并语义与"真机资产未动"。

### 变更

- `Rdsh.sh` 新增 `PLUGIN_ROOT`、`PATCHES_ROOT`、`MYDSH_REPO`、`SNAP_ROOT`、`STATE_SNAP_ROOT` 等旋钮；`rdsh backup <目标>` 的旧行为保留为 `--full`（并在 `snapshots/<版本>/` 下统一存放）。
- `trash_mv` 现在记录 `TRASH_LAST_DEST` 与各项新路径，供 `restore --merge` 等复用"刚被挪走的那一份"。

### 修复（都由冒烟测试抓出）

- **`${dry:+--dry-run}` 陷阱**：`dry=0` 也算"已设置" → 每次备份都变成 dry-run（什么都没写还报成功）。改为显式传 `dry|live`。
- **同一函数既报日志又返回路径**（走同一个 stdout）：`$(backup_one …)` 把日志一起吞进变量，路径也脏了。改为**返回值只走 stdout、叙述一律 stderr**。
- **`snap_files` 把 MANIFEST 自己算进文件数** → 写入前后各数一次导致 `--verify` 误报不一致。
- **只读快照会废掉增量**（实测后撤回）：`--link-dest` 的快速校验比的是全部保留属性，快照文件只读(0444)与源(0644)权限不同 → rsync 认为文件变了 → 不再硬链接。篡改改由 `--verify` 发现。
- **从快照恢复把 `MANIFEST.kv` 复制进数据 home**；以及恢复出的数据 home 只读（dsh 写不了自己的数据）。前者用 `--exclude=MANIFEST.kv`，后者用 `--chmod=Du+w,Fu+w`（仅在源是快照时）。
- `restore` 的位置参数归属：给了 `--type` 时第一个位置参数才是版本（此前被当成类型吞掉 → 解析到 `SNAP_ROOT` 层）。
- `rdsh backup --list` 不再用**表观大小**糊弄，改报"实际新增"（表观大小会把与旧快照共享的硬链接算进去）。

## 0.4.2 — 2026-09-29

### 新增

- **`rdsh du` —— rdsh 衍生物账本**（回收站 / 备份快照 / 调试沙箱 / fetch 临时 / 实例注册表陈旧项 / 启动日志的体积与份数，`--json` 可用）。
  **默认只列不删**；`--purge <类>` 才是真删，四道守卫：备份与 fetch 类**必须**给 `--older-than Nd`（备份是资产、fetch 可能正在下载）、没有 `--yes` 只预览、回收项小于 `RDSH_TRASH_KEEP_DAYS`（默认 7 天）要 `--force`、路径必须在白名单内。
  `--purge debug` **拒绝执行**并指向 `rdsh debug rm`（后者会先停实例、且只认带清单的环境）——不让新命令绕过既有安全逻辑。
- **`rdsh trash ls | restore <条目名|--last> [--force]` —— 带清单的回收站**。
  条目布局 `$TRASH_ROOT/<时间戳>-<标签>/{.rdsh-trash.kv, <被移动的东西>}`：清单记原路径、体积、原因、跨设备标记与**逐项还原命令**；同一次操作可带多个来源（如 `debug rm` 的 home + 清单文件）。
  `restore` 按清单逐项还原，**目标已存在则跳过不覆盖**（`--force` 才腾位）；还原后条目目录保留作痕迹（`restored_at` 写进清单）。
- **回收站默认改到 `$BASE/.dsh-suite/trash`（与 `BASE` 同文件系统）**：旧默认 `/tmp` 跨设备 `mv` 会退化成"复制+删除"，且 `/tmp` 可能是 tmpfs（≈内存），搬 GB 级目录有 OOM 风险。运行时检测到跨设备会**明说后果**并建议改 `TRASH_ROOT`。
- 新增 `tools/smoke-du.sh`（33 项断言）并接入 CI。

### 变更

- **原则修订（如实写进 README 与架构文档）**：原"永不 `rm`"改为"**默认永不 rm**"。唯一的真删路径是 `rdsh du --purge`（全脚本仅此一处 `rm -rf`），且带上面那四道守卫。
- `trash_mv` 统一了原先散落的回收实现（`debug rm` 此前自己拼 `/tmp/rdsh-trash-debug-*` 路径、无清单无索引）。
- `rdsh base` 多打一行回收站及其"是否同文件系统"。

### 修复

- **`ls … | wc -l` 的 pipefail 陷阱**（本批踩到）：glob 无匹配时 `ls` 退 2 → 管道失败 → `set -e` **静默退出**（rc=2、零输出）。改用 `du_count` 逐项判断存在性。
- 分类体积不再拿**父目录**充当（曾把整个 `MANAGE_ROOT` 的 6.7G 报成 "fetch 临时"的体积）。
- `du_size` 对不存在的路径返回 `0` 而不是 `-`。

## 0.4.1 — 2026-09-29

### 新增

- **`rdsh doctor`（`doctor.sh`）—— 一键只读体检，九个维度**：检出（版本/`node_modules`/`.installed` 回声/`.git/info/exclude`）、数据 home（存在/权限/体积）、**软链完整性**（断链 + 分叉；`profiles/node_modules` 那类**插件加载链**单独点名，因为断掉会让插件全部 failed to import）、插件一致性、状态账本（对象/角色合法性/路径存在性/baseline 是否真的可用/回声是否与账本一致）、运行实例（含"同一 `DSH_HOME` 双开"检测）、启动日志（权限 + `failed to import` 扫描）、磁盘与内存余量、配置解析。
  - **必报"检查了几个对象"**，总数 0 时报 error —— 拒绝"零检查却报全绿"（路线图已知风险条目）。
  - **退出码 = 最高严重度**（0/1/2），`--json` 输出可被 `json.load` 解析，供 restore/retire/migrate 程序化消费。
  - **全程只读**：冒烟测试对整个临时 BASE 做前后逐字节比对来证明这一点。
- **`rdsh state sync [<目标>|--all]`**：把账本回写成各检出的 `.installed`（刷新回声）。

### 变更

- `rdsh doctor` 走 `rdsh` 转发（与 `rdsh patch` 同一形态）；`tools/publish.sh` 白名单加 `doctor.sh`（计数改为动态）。
- doctor 的"回声陈旧"改为**比内容**（`key`/`role`）而非比流水行号 —— 后者任何单对象事件都会让其它回声落后一位，属于会天天报噪声的伪问题。
- CI 增加 `tools/smoke-doctor.sh` 一步（16 项断言）。

### 修复

- "查了但不存在"也算检查过 1 个对象（账本未播种 / 无插件权威 / 无日志目录 / 无 `ss`）—— 否则 `--only state` 在未播种的机器上会误报"零检查"。

## 0.4.0 — 2026-09-29

### 新增

- **`rdsh state` —— 状态账本（唯一权威）**。回答"谁是什么角色"，并消掉此前三份手写状态必然漂移的债：
  - **权威** `$BASE/.dsh-suite/state/versions.kv`（原子替换 `tmp`+`mv`，600；目录 700）；**流水** `state/journal.log`（**只追加**，`时间｜事件｜对象｜细节`）；**回声** 各检出里的 `.installed`（仍是"已构建"判据，但内容升级为 KEY=VALUE）；**视图** `$BACKUP_ROOT/回退基线.md`（**生成物**，不再手写）。
  - 角色：`installed` / `current` / `baseline` / `retire-candidate` / `retired`。`rdsh list` 新增角色列。
  - `rdsh state --init`：从现有检出（`.installed` 的 mtime、git remote、HEAD 短 commit）与旧 `回退基线.md` **反向推断**并**逐条打印依据**；旧手写文件 `mv` 进 `state/回退基线-历史.md` 留档（原文不改，打印还原命令）。`--dry-run` 连目录都不建。
  - `rdsh state show/role/render/journal [--init]`，以及给 `migrate.sh` 用的窄接口 `state record-migration`（只追加事件 + 两个字段，**不动角色**——角色由人或"在跑的实例"决定）。
  - 角色推断只认**有依据**的：在跑实例（`ss`+`/proc` 的检出目录 → 账本对象）判 `current`，旧基线 md 的最后一条回退动作判 `baseline`；其余留 `installed`。多个实例同时在跑时**不猜**。
- **`tools/smoke-state.sh` + CI 功能冒烟**：在临时 BASE（复制 `Rdsh.sh` 进去 + `RDSH_CONFIG` 指向临时文件）里跑 47 项断言，并在跑测试前后对**真机** state 资产做逐字节快照比对。

### 变更

- **`migrate.sh` 第 7 步不再手工追加 `回退基线.md`**（该文件已是生成物），改为调 `rdsh state record-migration` 记账再重生成视图；`Rdsh.sh` 不在或账本未播种时**只告警不致命**（迁移不该因为记账失败而失败）。
- 新增派生变量 `STATE_ROOT`（默认可覆盖，见 README 配置表）；`rdsh base` 的输出多一行状态账本。
- `.installed` 会被写进检出的 `.git/info/exclude`（本地、不进上游），避免污染 `git status`。

### 修复

- `rdsh install` / 自动安装完成后写的是**结构化回声**（含 role/commit/source），不再是空文件 `touch`；检出已就绪但账本缺记录时**自愈补登记**（只写事实，不改角色）。
- `state role` 对不存在的对象名会**报错**而不是凭空新建一行幽灵记录；非法角色被拒绝。

### 设计约束（写进代码，不是写在文档里）

- **状态只追加**：`journal.log` 永不改写；删除留墓碑。
- **不替用户定角色**：推断只写有依据的两项，且都打印依据；`state_set_role` 不创建对象。
- **两个 `set -euo pipefail` 陷阱**（本轮实测踩到）：`${#ARR[@]:-0}` 是非法替换；`while read` 读到 EOF 的非零状态在管道 + `pipefail` 下会被当成失败——后者曾让 `state --init` 静默退出。

## 0.3.0 — 2026-09-26

### 新增

- **多实例：`rdsh run [目标]…`**（`start` 保留为等价别名）。
  - **默认后台化**：走 `systemd-run --user --unit=dsh-web-<版本>-<端口>`，脱离终端与 DSH 自己的 cgroup（否则新实例会被旧实例的关停连带 dispose）。`--foreground` 回到"占着终端跑"的老行为。单元内部一律前台，并有 `DSH_LAUNCH_DETACHED` 兜底，结构上排除"套两层单元"。
  - **端口默认加一**：取在跑实例的最大端口 +1（一个都没有则 3080）；`--port N` 指定起始、`--step N` 定步长（多目标依次递增）。
  - **同一 `DSH_HOME` 拒绝双开**：多开会互相写 `workspace.json`/`settings`（会话级 flock 只保护单会话）。同版本多开走 `rdsh debug`。
  - 启动后等端口就绪再回报，并**校验端口 owner 确实是我们的 dsh web** 才登记。
- **`rdsh stop [目标|端口]`**：默认停"**端口最大的那一个**"（后进先出，与端口递增对称）；`--all` 从最大端口往小逐个停；`--dry-run` 只打印计划；`--timeout N`；`--probe` 只验证投递链路不发信号。
  - **托管实例走 `systemctl --user stop <unit>`**（一次收掉整个 cgroup，含 pnpm 包装进程）；未托管回落 SIGTERM + 等端口释放 + 归属校验补刀。
  - **自杀防护**：目标是本进程的祖先（就是你在用的那个实例）时，非交互环境直接拒绝；`--force` 确认后把自己投递到一次性 systemd 单元、延迟执行（`--delay`，默认 3s），让调用方先把当前回合落盘。
- **实例注册表 `$BASE/.dsh-suite/run/instances/<端口>.kv`**：**注解层，不是真相**。真相永远是 `ss` + `/proc`（PID/cwd/`DSH_HOME` 现场读）；注册表只补 `ss` 查不到的字段（kind、debug id、systemd 单元名、日志、启动时间）。注解丢失不影响识别，过期条目自动退休到 `run/stale/`（不 `rm`）。附带好处：新版本一上来就能管住"没登记过的旧实例"。
- **`rdsh debug`（可丢弃沙箱）**：`new|start|stop|ls|add|detach|rm|env`。
  - `debug new` **默认全新**：建一个**完全空**的 `DSH_HOME`（不播种 `settings`、不链作者资产、不链凭据）。实测首启后只剩 dsh 自己的 `.anonymous-user-id`/`profiles`/`storages` + 一个空凭据文件，**0 个软链**。
  - 按调试目的单独加料：`--assets`（软链作者资产）、`--creds`（软链凭据，读写同一份）、`--copy-creds`（独立复制并 `chmod 600` —— dsh 对凭据文件有"不得有组/其他位"的硬校验）；`detach` 反向摘掉，**只挪软链、真身不动**（前后快照逐字节一致）。
  - `debug rm`：先停实例 → home + 清单整体挪进 `/tmp/rdsh-trash-debug-*` → 打印还原命令。**永不 `rm`**，且硬白名单只认 `$BASE/.dsh-suite/debug/` 下带清单的环境。
  - **同版本多开的正路**：`debug new <版本> --tag t1 --start` 与 `--tag t2 --start` 各得一份独立 home 与端口。id 必须以字母开头，保证 `rdsh run <版本>` 永不撞上沙箱名。
- **`rdsh exec <版本|debug-id> -- <命令>`**：在指定环境（检出 + `DSH_HOME`）里跑一次性命令。
- `rdsh status` 升级为**实例表**：端口 / PID / 版本 / 检出 / `DSH_HOME` / URL / 单元 / 启动时间，标出 `debug:<id>` 与"← 你所在的实例"。

### 变更

- `rdsh run`/`start` **默认后台化**（老行为用 `--foreground`）；后台启动时**显式 `--setenv` 转发 `RDSH_*`/`DSH_*`** —— systemd 用户单元只继承 `PATH`/`HOME`/`XDG_RUNTIME_DIR`，**不继承自定义变量**（实测）。
- **启动日志按端口分家**（`web-<版本>-<端口>.log`），`rdsh logs` 优先取"该版本在跑实例的端口"，再回退默认端口、再回退旧命名 `web-<版本>.log`。
- **`rdsh-restart.sh` 适配 0.3.0** 并新增日志自兜底：dry-run 用 `--takeover` 放行"同一 home 已在跑"（重启本来就会停掉它），启动时加 `--foreground --takeover` 并**钉住 `--port "$PORT"`**（否则会被"最大端口+1"挪走）；调用方没给 `DSH_RESTART_LOG` 时**自己定一个**（先探可写，探不到就警告并继续）——此前经 `reboot` 插件触发的重启只进 journal，事后翻查麻烦。`DSH_RESTART_NOLOG=1` 可关。
- **`migrate.sh` 探针 v2**（本机 2026-09-25 的改动，此前未发布，本次一并发布）：第 6 步改用 `compat-check` v2 的 CLI（`--home/--checkout/--scope/--selftest/--from`，可选 `--live` 实机实测门），退出码 = 最高严重度（P1：只提示不拦），旧版探针回退时明确告警。

### 设计约束（都写进代码，不是写在文档里）

- **归属校验是唯一红线**：只对过得了 `is_dsh_web_pid`（cmdline 是 web 入口 + cwd 是已管理检出或名字像 dsh 检出）的进程动手；**没有 `--force` 能覆盖这一条**；不用 `pkill/pgrep -f`；**绝不发 `-9`**。
- **一切"停"都要能说清杀谁**：`--dry-run` 打印目标与依据（PID / cwd / 走 `systemctl` 还是 SIGTERM）。

## 0.2.2 — 2026-09-25

### 变更

- **`rdsh fetch` 默认改为 `git clone --depth 1 --branch <tag>`**（此前默认归档 tarball）。理由：rdsh 的下游能力全都吃 `.git` —— `rdsh patch export` 在无 git 的检出上**直接失败**（`patch-manager.sh` 首句判定），`git apply --3way` 退化成 `patch -p1 --merge`，上游 diff、`git status` 干净判定、`tag → commit` 溯源也都需要对象库；而 tarball 省下的是 23MB vs 151MB 的下载量，相对 2GB 级检出（`.git` 约 200MB ≈ 8%）不是决定性收益。新默认同时与官方 README「Run from source」的 `git clone` 一致。
- **`--tarball` 保留为回退**（网络极差时的单次 HTTPS + 重试）；用归档方式拉取**成功后新增告警**，当场说明该检出没有 `.git`、不能 `rdsh patch export`。
- `--git` 仍可作为显式写法（与默认等价）；`--full` 仍表示克隆完整历史。

## 0.2.1 — 2026-09-19

### 变更

- **许可证：改为 [MIT](LICENSE)**（同日早些时候的决定是「暂不加」，现更新）。添加 `LICENSE`，README 的「许可证」一节改为 MIT 声明。

## 0.2.0 — 2026-09-19

### 新增

- **`tools/publish.sh`（维护者工具）**：本机工作目录（权威）→ 仓库的**单向**发布。按显式白名单搬运脚本，**不通配扫目录** —— 本机目录里的 dsh 检出（上游代码）永远不会被带进仓库。`--check` / `--stage` / `--dry-run`。
- **《DSH 升级与回退指南》**（[docs/升级与回退指南.md](docs/升级与回退指南.md)）：升级/回退逐条命令、升级前检查单、升级特有坑、升级后验收清单、回退演练、命令速查。

### 变更

- **`patch-manager.sh`**：补丁仓与备份根改为可配置 —— `--patches` > `RDSH_PATCHES` > 配置项 `PATCHES`；`RDSH_BACKUP_ROOT` > 配置项 `BACKUP_ROOT`。此前两者写死为 `$BASE` 下，把目录移出 `$BASE` 后会失效（默认路径下行为不变）。
- **CI**：`shellcheck` 由「恒成功」推进为 **error 级阻塞、warning 级咨询**（当前 error = 0；warning 40 条已逐个分诊，均为误报或无害，见 [docs/路线图.md](docs/路线图.md)）。
- README 的「已知限制」与「许可证」两节更新。

### 决定记录

- **许可证：暂不加**（保留全部权利）。这是 2026-09-19 的决定；改为 MIT = 加 `LICENSE` 文件 + 更新 README 对应一节。

## 0.1.1 — 2026-09-19

### 新增

- **可移植性**：未显式配置 `MANAGE_ROOT`、且 `$BASE/dsh` 不含 `Rdsh.sh` 时，回退到脚本自身所在目录 —— `git clone` 到任意目录后即可运行；有既定布局（`$BASE/dsh`）时行为不变。`RDSH_MANAGE_ROOT` 与 `rdsh base` 仍优先。
- **检出校验**：只把根目录含 `package.json` 的目录当作 dsh 检出，避免把工具自带的 `docs/`、`examples/` 误列成"版本"。
- **CI**：新增「可移植性冒烟」；`--help` 冒烟改为在**干净 `HOME`** 下执行（贴近"别人 clone 下来"的真实场景）。

### 修复

- `patch-manager.sh`：`--help` 此前会被当作子命令消费，进而在**没有补丁仓的机器上直接退出**、看不到用法。现于参数解析前短路。
- `patch-manager.sh` / `rdsh-restart.sh`：`--help` 曾用写死行号打印头部，会把代码行混进帮助文本；改为「打印到分隔线」。
- CI 的 `shellcheck` 作业此前依赖已失效的第三方 action，现改用 runner 自带 shellcheck（仍为咨询性、不阻塞）。

> 对应提交 `17e2f20`、`379c68c`。

## 0.1.0 — 2026-09-19

首次整理发布。内容来自作者机器上 `~/Mapp/dsh/` 的内测脚本（2026-09-08 ~ 09-18 陆续写成并实测）。

### 包含

- 主入口 `Rdsh.sh`（v4）：list / status / start / add / install / data / backup / logs / base / fetch / patch
- `migrate.sh`（v1）：跨版本迁移器，七步、幂等、无 `rm`、`--dry-run`
- `reindex-workspaces.sh`：重建工作区归属
- `plugin-sync.sh`：插件一致性 check / sync / adopt / init / status
- `rdsh-restart.sh`：安全重启（systemd 逃逸舱、`--probe` 演练）
- `patch-manager.sh`：补丁 list / status / apply / revert / export

### 相对内测版的改动（发布前整理）

- **脱敏**：移除注释与提示文本中的个人绝对路径与私有文档引用，改为 `$HOME` / `$BASE` / 仓库内文档引用。
- **修正**：`rdsh patch` 转发目标由 `$BASE/dsh/patch-manager.sh` 改为 `$MANAGE_ROOT/patch-manager.sh`，与 `MANAGE_ROOT` 可显式覆盖的设计一致（默认路径下二者等价）。
- 新增 `README.md`、`CHANGELOG.md`、`docs/`、`examples/config`、CI。

### 内测期里程碑（供追溯）

- 2026-09-17：跨版本迁移闭环；真实升级 0.1.3-alpha.2 → 0.1.6-alpha.1 并验收。
- 2026-09-18：插件权威副本 + `plugin-sync`；补丁工具链；安全重启与自动续跑。
- 2026-09-18：`plugin-sync` 加 mtime 方向守卫（修「单向覆盖把新版盖回去」风险）。

## 未发布（规划）

见 [`docs/路线图.md`](docs/路线图.md)。
