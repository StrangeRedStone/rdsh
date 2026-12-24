# rdsh —— DSH 多版本运维工具链

> 让一台机器上**并存多个 [DeepSeek Harness](https://github.com/deepseek-ai/deepseek-harness)（dsh）版本**成为常规操作：每版本独立数据根，升级 / 回退 / 插件 / 补丁都有工具兜底。
>
> 本仓库是作者机器上实际运行、逐条实测过的脚本集合；不是设计稿。
>
> **先看这一句**：rdsh 是给「**已经在用 dsh、想在一台机器上管理多个版本**」的人用的。如果你只是想跑一个 dsh，直接用 `pnpm dlx @deepseek-ai/dsh web` 就行，**不需要本工具**。

## 本仓库的构成：加载器 + 模组 + 附属

**加载器 = `Rdsh.sh`**：2.0 起只做三件事——定位自己、载入 `modules/00-runtime.sh`、把命令行交给运行时。**它不实现任何子命令**。

**内置模组 = `modules/*.sh`**：功能全部在这里（`kind=shell`，文件头自带清单，由运行时载入）。命令 → 模组只认清单，不再维护第二份命令表。

**外部模组 = `kind=exec`**：独立可执行文件，装在 `$BASE/.dsh-suite/modules/`，运行时只 `exec`、不 `source`；可从网络索引安装（`rdsh module install`，默认直接安装、sha256 硬校验）。

**附属**：主脚本**没有实现**的能力放在独立脚本里，模组通过 `!脚本` 转发；每个附属可**单独阅读**，全部收在 [`docs/附属/`](docs/附属/)。

| 附属 | 一句话 | 谁在用 |
|---|---|---|
| [`doctor.sh`](docs/附属/doctor.sh.md) | 九维体检 + 断链修复（只读为主，改前写可还原清单） | `rdsh doctor` |
| [`migrate.sh`](docs/附属/migrate.sh.md) | 跨版本迁移：备份→建链→搬数据→探针→回退基线 | `rdsh migrate` |
| [`bootstrap.sh`](docs/附属/bootstrap.sh.md) | 自举安装（新机器可从零、可离线） | 直接执行 |
| [`plugin-sync.sh`](docs/附属/plugin-sync.sh.md) | 插件权威 ↔ 各 home 副本（三个方向开关） | 直接执行 |
| [`patch-manager.sh`](docs/附属/patch-manager.sh.md) | 上游补丁集 apply/revert/list（**最贵的一层**） | 直接执行 |
| [`rdsh-restart.sh`](docs/附属/rdsh-restart.sh.md) | 重启 + 飞轮续转（含跨进程兜底） | `rdsh restart` / `reboot` 插件 |
| [`tools/publish.sh`](docs/附属/publish.sh.md) | 维护者：本机 → 发布仓库（白名单 + 隐私守卫） | 维护者手动 |
| [`plugins.d/`](docs/外部能力.md) | 旧版外部能力（iface=1，仍兼容） | `rdsh <能力名>` |

> **规范**：[`docs/模块化规范.md`](docs/模块化规范.md)（加载器 / 清单 / 索引 / 兼容性）。
> 机器可读的**能力清单**：`rdsh bridge --spec --json`；人读的按脚本速查：[`docs/能力与命令总表.md`](docs/能力与命令总表.md)。
> 架构与路线：[`docs/架构.md`](docs/架构.md) · [`docs/路线图.md`](docs/路线图.md)；排障：[`docs/故障手册.md`](docs/故障手册.md)。

## 它解决什么

| 痛点 | rdsh 的做法 |
|---|---|
| 换一个 dsh 版本 = 一次高风险手工搬迁 | `migrate.sh` 一条命令：备份 → 建链 → 搬数据 → 装插件 → 探针 → **临时端口启动冒烟** → 记回退基线；源/目标支持 `rdsh ls` 序号（如 `rdsh migrate 1 2`）；profile `link:`/`created-plugins`/依赖自动归位；`--dry-run` 严格零写入 |
| 多版本并行时数据互相污染 | 每个版本独立 `DSH_HOME`（`$BASE/.dsh-suite/data/<版本>/`） |
| 与版本无关的作者资产（skills / lessons / AGENTS）在版本间分叉 | 外置到**稳定根** `$BASE/.dsh-suite/shared/`，各版本 home 内只建软链 |
| 插件代码在新旧版本各存一份、修一处另一处不变 | **权威副本** `$BASE/.dsh-suite/plugins/` + `plugin-sync.sh`（带方向守卫；构建记录优先，缺失回退 mtime） |
| 升级换了检出，打过的补丁全丢 | `patch-manager.sh` 重放补丁，冲突即停手、绝不半应用 |
| 升级后想回退但没有基线 | 每次迁移把「源/目标/备份/还原命令/探针结论」追加进 `回退基线.md` |

## 命令一览

主入口 `rdsh`（即 `Rdsh.sh`）：

| 子命令 | 作用 |
|---|---|
| `rdsh` / `rdsh run [版本\|序号\|路径]…` | 列表菜单 / 启动 1..N 个实例（默认**后台化** + 端口**递增**；`--dry-run` 预览，`--foreground` 占终端） |
| `rdsh stop [目标\|端口]` | 停实例：默认停"**端口最大的那一个**"（后进先出）；`--all` 从大到小、`--port N` 点名、`--dry-run` 只打印、`--probe` 只验投递链路 |
| `rdsh list` | 列版本（检出状态 / 数据目录）；**current 固定序号 1**，未指定目标默认 current |
| `rdsh cd [目标] [--print]` | 进入目标目录的子 shell（等价于 `cd` 到那里；`exit` 返回）；`--print` 只打印绝对路径（脚本/`$(...)` 用） |
| `rdsh module list\|index\|search\|...` | **模组管理**：列内置/已装；网络索引（多源，`--refresh`）；安装外部模组（**默认直接安装**，`--dry-run` 只出计划，sha256 硬校验，网络只允许 `exec`）；移除进回收站；校验哈希/接口/依赖 |
| `rdsh index [N]` / `rdsh search <关键词>` | `rdsh module index` / `search` 的顶层简写；`index 5` 只看最近 5 条 |
| `rdsh compat [--json]` | **兼容性矩阵**：加载器/模组 iface、已装 DSH 版本与各模组声明的 `dsh=` 范围；退出码 0/1/2 |
| `rdsh version` | 加载器版本、模块/外部能力 iface、模组目录 |
| `rdsh status` | 运行实例（全部端口，含 `debug:<id>` 与"你所在的实例"）+ 数据总览 |
| `rdsh debug new\|start\|stop\|ls\|add\|detach\|rm\|env` | **可丢弃沙箱**：`new` 建全新空 `DSH_HOME`（不播种、不链任何东西），`add/detach` 按调试目的加/摘作者资产与凭据，`rm` 先停实例再整体挪进回收目录（**永不 `rm`**）+ 还原命令 |
| `rdsh exec <版本\|debug-id> -- <命令>` | 在指定环境里跑一次性命令（排障用） |
| `rdsh add <检出路径>` | 把检出纳入管理 |
| `rdsh install [版本]` | `pnpm install` + 构建 + 打标 |
| `rdsh uninstall <目标…> [--dry-run\|--apply]` | **install 的反面**：只把 `node_modules` 与 `.installed` 移进回收站（回到"未安装"态，可整体还原），**检出与数据 home 都不动**。默认只出计划；在跑的拒绝；重装用 `rdsh install`。退役是 `rdsh retire`，两者别混 |
| `rdsh data [-o] [版本]` | 显示 / 打开数据目录 |
| `rdsh backup [<目标>\|--all] [--snapshot\|--full] [--state] [--verify] [--keep N]` | **本地**快照数据 home 与状态账本。`--snapshot` 用 `rsync --link-dest` 做**增量**（未变化的文件是硬链接，只存变化）；`--verify` 核查快照定稿后有没有被改过；`--keep N` 保留策略（超出的进回收站）；`--list` 列快照 |
| `rdsh restore --list` / `--type <类> [--from <源>] [--file <路径>] [--diff] [--merge] [--yes]` | 从**本地快照 / 本地克隆 / 远端仓库**恢复。`data`/`state` **只认本地源**；凭据默认不恢复（`--with-creds`）；记忆三库默认**按条目追加**；覆盖前既有目标整体进回收站；收尾自动调 `doctor` |
| `rdsh logs [-f] [-o] [--clean] [版本]` | 查看启动日志（显示时自动打码 token；按端口分家） |
| `rdsh base [路径] [--unset]` | 查看 / 设置基目录（只改指向，**不搬数据**） |
| `rdsh fetch [5] [rc\|alpha] / <版本>` | 从 GitHub 列举 / 下载版本（默认 `git clone --depth 1`；`--tarball` 走归档，无 `.git`）。不带版本即列举：默认**最近 20 个、全部渠道**；`fetch 5` 看 5 条，`fetch rc 3` 只看 rc；`-n N`/`-a` 看更多，`-r`/`-A` 过滤 |
| `rdsh du [--purge <类>] [--older-than Nd] [--yes] [--force] [--json]` | **衍生物账本**：回收站 / 备份快照 / 调试沙箱 / fetch 临时 / 注册表陈旧 / 启动日志的体积与份数。**默认只列不删**；`--purge` 才是真删（备份类必须给 `--older-than`；回收项小于 `RDSH_TRASH_KEEP_DAYS`（默认 7 天）要 `--force`） |
| `rdsh trash ls / restore <条目名\|--last> [--force]` | **回收站**（"永不 rm"的落点）：每个条目自带清单（原路径 / 体积 / 原因 / 逐项还原命令 / 跨设备标记）。`restore` 目标已存在则跳过不覆盖，`--force` 才腾位 |
| `bootstrap.sh [--base <路径>] [--from <目录\|tarball>] [--with-dsh <版本>] [--dry-run]` | **自举安装**：新机器上还没有 rdsh 时用它（独立可跑）。七步：依赖自检 → 取本体（clone / 离线）→ 建目录 → **写配置（只补缺键）** → 落 `rdsh` 入口软链 → 可选装一个 dsh → 三条只读命令验收。全程留日志 |
| `rdsh selfupdate [--from <目录>] [--repo <url>] [--dry-run] [--quick]` | 更新 rdsh **自己**：备份回滚点 → 语法 + 隐私守卫 + 冒烟 → **原子替换**（临时名 + mv）→ 失败自动回滚。回滚点就是 `--from` 的 `.dsh-suite/backup/dsh-scripts-*` |
| `rdsh bridge --spec [--json]` | **门面契约**：把 rdsh 的能力清单（id/子命令/参数/风险等级/默认参数）交给 dsh 插件。插件只是注册器 —— 加子命令不用改插件；危险能力的默认（dry-run / 只出计划）在契约里就定死 |
| `rdsh restart [<目标>] [--dry-run] [--probe] [--delay N] [--force] [--log <文件>]` | 重启入口（转发 `rdsh-restart.sh`：systemd-run 逃逸舱 + 等端口释放 + 无人值守 headless 接手）。**输出落点会打印出来**（在 systemd 托管的 dsh 里，脚本按设计写日志文件而不是 stdout） |
| `rdsh wake ls\|show <会话id>` | **只读**看唤醒台账：重启后要续转哪些会话（目录 `<数据 home>/wake/<会话id>.json`） |
| `rdsh state rebind <旧路径\|键> <新路径>` | 检出名改了/挪了 → 把账本身份**重绑**到新路径（不新建编号）；`--dry-run` 先看 |
| `rdsh state rename <目标> [<新名>] [--apply]` | **目录名规范化**：`mv` + 账本 + `.map` + 实例注册表一次改齐（默认 dry-run；同级同名会拒绝） |
| `rdsh restart --wake <提示词> --session <会话id>` | 重启**并在重启前登记"重启后继续做什么"**（无人值守时 rdsh-restart.sh 接手） |
| `rdsh wake add <会话id> <提示词>` / `rdsh wake del <会话id>` | 唤醒台账登记/撤销（`del` 移进回收站；都支持 `--dry-run`） |
| `rdsh doctor --only entry` | **入口链自检**：PATH 里的 `rdsh`、`<检出>/rdsh`、桌面图标 `Exec`、入口目录是否在 PATH；断哪条给修复命令 |
| `rdsh doctor --fix-links [--apply]` | 断链**分类 + 重指**：①挂回本 home 自己的检出 ②同版本兄弟目录 ③无法判定；先写备份清单（可逐条还原），默认 dry-run |
| `rdsh settings show\|keys\|carry\|register` | **settings.yaml 的查看 / 携带 / 登记**：`carry` 是 **schema 感知**合并（同名键取源值、目标独有键保留、源独有键附带并告警），旧文件先进回收站；登记会写路径 + sha 指纹进账本 |
| `rdsh retire [<目标…>] [--plan\|--apply] [--force]` | **退役**：把五类足迹（检出 / 数据 home / home 内插件链 / **指向它们的**外部软链** / 日志+注册表+`.map`+账本）逐项清点后**整体挪进同一个回收条目**（可整体还原）。**默认只出计划**；在跑的拒绝；回退基线或最后一版可启动版本要 `--force` 并当场写明后果 |
| `rdsh scan --path <目录> \| --staged \| --files <文件>…` | **隐私守卫**：扫私钥 / 令牌 / 凭据文件 / 会话数据（error）与绝对家目录 / 邮箱 / 大文件（warn）。**报告不回显敏感值**；必报"扫了几个文件"，0 个报 error；退出码 0/1/2（`--strict` 把 warn 提级）。`tools/publish.sh --stage` 与「我的 dsh」的 `backup.sh --commit` 都会先过它 |
| `rdsh doctor [--only <维度,…>] [--json] [--quiet]` | **一键只读体检**（九个维度：检出 / 数据 home / 软链完整性 / 插件一致性 / 状态账本 / 实例 / 日志 / 磁盘内存 / 配置）。**必报"检查了几个对象"，总数为 0 时报 error**；退出码 `0` 无发现 / `1` 有 warn / `2` 有 error —— restore / retire / migrate 共用它 |
| `rdsh state [list\|show\|role\|render\|sync\|journal\|--init]` | **状态账本（唯一权威）**：谁是什么角色（`current`/`baseline`/`retire-candidate`/`retired`）。权威是 `$BASE/.dsh-suite/state/versions.kv` + 只追加的 `journal.log`；各检出里的 `.installed` 是它的回声（KEY=VALUE），`回退基线.md` 是它的**生成视图** |
| `rdsh patch …` | 转发到 `patch-manager.sh` |
| `rdsh plugins [子命令…]` | **插件维护单入口**（转发 `plugin-sync.sh`）：`status`/`sync`/`adopt` 等；权威副本 `$PLUGIN_ROOT`，各版本 home 内是可覆盖副本 |
| `rdsh plugin new\|check\|ls` | **外部能力脚手架**：`new` 在 `plugins.d/` 生成可跑骨架；`check` 校验可执行/`--manifest`/iface/6 字段/`x-` 前缀/id 唯一；`ls` 列出已装能力 |

> `start` 与 `run` 等价（兼容别名）。多实例归属靠"**端口 + DSH_HOME**"两个维度：
> 同一 `DSH_HOME` 拒绝双开（会互相写 `workspace.json`/`settings`）；**同版本多开走 `rdsh debug`**。

配套脚本：

| 脚本 | 作用 |
|---|---|
| `migrate.sh` | 跨版本迁移器（七步、幂等、**全脚本无 `rm`**、`--dry-run`） |
| `reindex-workspaces.sh` | 重建工作区归属（手拷会话后 UI 显示「未分组」时用；**须先停实例**） |
| `plugin-sync.sh` | 插件一致性：`--check` / `--sync` / `--adopt` / `--init` / `--status`（构建记录优先，缺失回退 mtime） |
| `tools/plugin-build-record.sh` | 构建结束时写插件 `.build-record.json`（source/builtAt/checksum） |
| `plugins.d/session-archive.sh` | 会话档案：collect/ls/show/export/verify/inject/browse；show/export 支持裸对象目录 |
| `rdsh-restart.sh` | 安全重启当前 web 实例（systemd 逃逸舱；停旧实例统一走 `rdsh stop`；`--dry-run` / `--probe`） |
| `patch-manager.sh` | 补丁管理：`list` / `status` / `apply` / `revert` / `export` |

每个脚本都支持 `--help`。

## 目录布局

全部由**单一旋钮 `BASE`** 决定（默认 `$HOME/Mapp`）：

```
$BASE/
├── dsh/                  # 本仓库 + 各版本检出（<检出目录>/ 自动扫描）
├── .dsh/<版本号>/        # 每版本独立数据根（DSH_HOME）
├── .dsh-shared/          # 与版本无关的作者资产（软链进各 home）
├── .dsh-backup/          # 备份 + 回退基线.md（生成物）+ snapshots/ + state-snapshots/
├── .dsh-logs/            # 启动日志（700/600，含访问 token）
├── dsh-plugins/          # 插件的唯一权威副本
└── .dsh-suite/           # 运行期状态（新件都在这一层，可用配置逐项改位置）
    ├── state/            #   状态账本：versions.kv + journal.log（唯一权威，700）
    ├── run/              #   实例注册表（注解层；真相是 ss + /proc）
    ├── debug/            #   调试沙箱（rdsh debug）
    └── trash/            #   回收站：<时间戳>-<标签>/ + 清单（**与 BASE 同文件系统**）
```

## 依赖

- **必需**：`bash` 4+、`git`、`coreutils`、`python3`、`jq`
- **启动/重启**：`iproute2`（`ss`）、`systemd`（`systemd-run --user`）、`flock`
- **构建/安装**：`node` + `pnpm`
- **备份**：`rsync`

## 快速开始

```bash
# 0) 依赖：node + pnpm。注意 **pnpm 不在 bootstrap 的依赖自检里**，要先自己装好
# 1) 本仓库落在检出根 $BASE/rdsh（BASE 默认 $HOME/Mapp；见下方"配置"）
git clone <repo-url> ~/dsh/rdsh
chmod +x ~/dsh/rdsh/*.sh

# 2) 装一个入口命令
mkdir -p ~/.local/bin
ln -s ~/dsh/rdsh/Rdsh.sh ~/.local/bin/rdsh

# 3) 看看有什么版本可下
rdsh fetch --list

# 4) 下载并安装一个版本
rdsh fetch 0.1.6-alpha.1 --install

# 5) 启动
rdsh start
```

> **想换位置**：rdsh 是**单一旋钮**——`rdsh base <新BASE>`、环境变量 `RDSH_BASE`、或配置文件里的一行 `BASE=` 决定一切：检出根 `$BASE/rdsh`，数据/资产/备份/日志/插件全在 `$BASE/.dsh-suite/*`。改指向**不搬数据**。
> **新机器**上还没有 rdsh 时用 `bash bootstrap.sh --base <路径>`（未指定且是交互终端时**会先问一句**；`--yes` 跳过）。

## 退出码

**机器可判**，按命令族区分：

| 命令族 | 退出码 |
|---|---|
| `run` / `start` | **0** 全部实例已确认就绪 · **1** 有实例**没起来**（投递失败/端口被占） · **3** 已投递、但未在 `--timeout` 内**确认就绪**（单元仍在后台跑 → 用 `rdsh status` 或 `ss -ltnp` 确认） |
| `doctor` | **0** 干净 · **1** 有 warn · **2** 有 error（`--strict` 把 warn 当 error） |
| `migrate` / `restore` / `retire` | **0** 无发现 · **1** 有 warn · **2** 有 error（= 最高严重度） |
| `bootstrap.sh` | **0** 成功 · **4** 入口没落成（其余步骤照跑，让用户看到全貌） |

> 为什么 `run` 超时是 3 而不是 0：这条命令的契约是「**确认就绪**才算成功」。没确认就报 0 = 假阳性验收；而和"真的没成"共用 1 又让调用方分不清——所以给一个专用码（2026-10-12 改）。

## 配置

优先级：**环境变量 > 配置文件 > 默认**。配置文件默认 `~/.config/rdsh/config`（纯 `KEY=VALUE`，**不 source**，可用 `RDSH_CONFIG` 指定）。示例见 [`examples/config`](examples/config)。

路径类变量由 `tools/render-docs.sh` 从 `rdsh base --print-paths` 生成（**勿手改**；CI 逐字节校验）：

<!-- PATHS:BEGIN -->
| 派生路径 | 默认值（相对 `$BASE`） | 环境变量覆盖 | 用途 |
|---|---|---|---|
| `BASE` | 默认 `$HOME/Mapp`（本机实际值见 `rdsh base`） | `RDSH_BASE` | 唯一旋钮；下列默认值都由它派生 |
| `MANAGE_ROOT` | `$BASE/rdsh` | `RDSH_MANAGE_ROOT` | 检出根（`Rdsh.sh` 与各检出所在；经典 `$BASE/dsh` 自动回退） |
| `DATA_ROOT` | `$BASE/.dsh-suite/data` | `RDSH_DATA_ROOT` | 数据根（每版本一个 `DSH_HOME`） |
| `SHARED_ROOT` | `$BASE/.dsh-suite/shared` | `RDSH_SHARED_HOME` | 作者资产稳定根（skills / 三库 / AGENTS） |
| `BACKUP_ROOT` | `$BASE/.dsh-suite/backup` | `RDSH_BACKUP_ROOT` | 备份根（快照 + 回退基线） |
| `LOG_DIR` | `$BASE/.dsh-suite/logs` | `DSH_LOG_DIR` | 启动日志（含访问 token，勿外传） |
| `RUN_DIR` | `$BASE/.dsh-suite/run` | `RDSH_RUN_DIR` | 实例注册表（注解层；真相是 `ss` + `/proc`） |
| `STATE_ROOT` | `$BASE/.dsh-suite/state` | `RDSH_STATE_ROOT` | 状态账本（唯一权威）：`versions.kv` + `journal.log` |
| `TRASH_ROOT` | `$BASE/.dsh-suite/trash` | `RDSH_TRASH` | 回收站（默认与 BASE 同文件系统） |
| `PLUGIN_ROOT` | `$BASE/.dsh-suite/plugins` | `RDSH_PLUGIN_ROOT` | 插件权威副本 |
| `PATCHES_ROOT` | `$BASE/.dsh-suite/patches` | `RDSH_PATCHES` | 补丁仓 |
| 默认端口 | `3080` | `DSH_WEB_PORT` / `--port` | dsh web 监听端口 |
<!-- PATHS:END -->

其余非路径变量的默认值（手写；变动频率低）：

| 变量 | 默认 | 含义 |
|---|---|---|
| `RDSH_TRASH_KEEP_DAYS` | `7` | 回收项小于这个天数时，`du --purge trash` 需要 `--force` |
| `RDSH_MYDSH_REPO` | （空） | 「我的 dsh」本地克隆路径；`rdsh restore` 不写 `--from` 时用它 |
| `RDSH_CONFIG` | `~/.config/rdsh/config` | 配置文件路径 |

## 状态账本（state，0.4.0 起）

回答一个问题：**谁是什么角色**。此前这件事有三份手写来源（各检出里的 `.installed`、实例注册表、`回退基线.md`），必然漂移；现在收成一处：

| 角色 | 出处 | 用途 |
|---|---|---|
| **权威** | `$STATE_ROOT/versions.kv` | rdsh 唯一可写的状态源（原子替换，700） |
| **流水** | `$STATE_ROOT/journal.log` | **只追加**的事件历史（`时间｜事件｜对象｜细节`） |
| **回声** | `<检出>/.installed` | KEY=VALUE；文件**存在**仍表示"已构建" |
| **视图** | `$BACKUP_ROOT/回退基线.md` | 人读；由上面三者**生成**，不再手写 |

角色取值：`installed`（已安装未定）/ `current`（当前在用）/ `baseline`（回退基线）/ `retire-candidate`（可删）/ `retired`（已退役）。

老机器首次用：`rdsh state --init`。它会从现有检出（`.installed` 的 mtime、git remote、HEAD）和旧 `回退基线.md` **反向推断**，**逐条打印它推断了什么**，并把旧的手写文件移进 `$STATE_ROOT/回退基线-历史.md` 留档（`mv`，原文不改，还原命令会打印）。

> `.installed` 写在检出里，所以 `rdsh` 会把它加进 `.git/info/exclude`（本地生效、不进上游）——否则它会污染 `git status`，动摇补丁工具的"干净树"前提。

## 扩展 rdsh：外部能力（插件）

> **附属/专页**，完整说明见 [`docs/外部能力.md`](docs/外部能力.md)。
> `plugins.d/` 下任何可执行文件自报 `--manifest` 即成为 rdsh 命令，并聚合进 `rdsh bridge --spec`。

## 装到新机器（自举安装，0.8.0 起）

> **附属**，完整说明见 [`docs/附属/bootstrap.sh.md`](docs/附属/bootstrap.sh.md)。
> 在新机器上从零装好 rdsh（可离线）；未指定位置且是交互终端时**会先问一句**，`--yes` 跳过。

## rdsh 不在 / 坏了时（0.9.1 起）

> **附属/专页**，完整说明见 [`docs/应急启动.md`](docs/应急启动.md)。
> rdsh 本身坏了也能手工把 dsh 起回来；卡里所有路径都从 `BASE` 推导，不写死机器路径。

## 一个门面（0.9.2 起）

**agent 表面只有一个**：插件 `rdsh-bridge` 读 `rdsh bridge --spec --json` 的能力清单，一个能力注册一个工具。
加一个 rdsh 子命令**不用改插件**——这是"门面可扩展"的全部含义。

- 危险能力的默认由契约定死：`write` 带 `--dry-run`、`destructive` 只出计划；
  真要动手传 **`live:true`**（去掉安全默认），`destructive` 还要 **`confirm:true`**。
- `reboot` 插件**不再**注册 `dsh_restart` 工具（避免两个等价工具=两个头），只保留两件必须在进程内的事：
  boot 时消费唤醒台账、用户命令 `/restart`（侧栏按钮依赖）。要回退旧行为：在 `cordis.patch.yml`
  的 reboot 条目加 `config: { exposeTool: true }` 后重启。

## 能力与界面的分层（作法，0.7.0 起）

- **rdsh（脚本）管**："这个 dsh 装了什么、在哪、什么状态、怎么退" —— 一律是**能脱离 dsh 运行的脚本**（dsh 挂了也能用）。
- **dsh 插件管**："在 dsh 里面怎么用、怎么看" —— 工具/命令/按钮，**薄**，逻辑转发给脚本。

重叠区一律「**逻辑进脚本、界面进插件**」，**脚本是权威**。落地靠 `rdsh bridge --spec --json` 的能力清单：插件读清单注册工具，所以加子命令不用改插件；`write` 默认带 `--dry-run`、`destructive` 默认只出计划，**门面不替用户改默认**。据此，与本仓库功能重叠的插件（如"重启"）可以退出历史，只留门面。

### 检出改名 / 移动（0.9.0 起）

身份绑在**绝对路径**上，所以改名必须显式处理：

- 改名后跑 `rdsh state rebind <旧路径|键> <新路径>`（或直接 `rdsh state --init` / `rdsh install`，会**自动识别**改名并重绑，**不会再铸出"同版本第二份"的幻影编号**）
- 想顺手把名字改成规范名（`deepseek-harness-dsh-<版本>`）：`rdsh state rename <目标> --apply`
- **dsh 自己在 boot 时也会把"安装根"的包以绝对路径链进 `$DSH_HOME/...`** → 改名会让这些链断掉；
  `rdsh doctor` 会按 home 报数，用 `rdsh doctor --fix-links --apply` 修复（改前自动写备份清单）

### settings.yaml（每版本一份，0.6.0 起）

顶层键数**随版本变**（实测 `0.1.3-alpha.2` 有 8 个、`0.1.6-alpha.1` 有 12 个），所以**不**做稳定根软链 —— 共享一份会让新版本读到不认识的键、旧版本读到缺失的键。做法是：

- 每版本一份真文件；
- 迁移时 `rdsh settings carry` **schema 感知**合并：**同名键取源值**（你的选择被带走）/ **目标独有键保留**（新 schema 自己的）/ **源独有键附带并告警**（新版本可能不认）；旧文件先进回收站（可还原）；
- 账本登记 **路径 + sha 指纹**，`rdsh settings show` 能一眼看出"与账本一致"还是被改过。

### 同版本共存（`-2` 次号，0.5.3 起）

同一台机上**可以并存同版本的多个检出**（`fetch` 默认目录名撞车时会自动加次号）。规则：

- **对象键** = `0.1.6-alpha.1`（首份）/ `0.1.6-alpha.1-2` / `-3`…，**全链一致**：检出目录名、数据目录、`rdsh list` 显示名、状态账本键、快照目录名。
- **数据 home 自动分开**：`$DATA_ROOT/<键>`，并把映射写进 `.map` 的 `dir|` 行。两份检出**各自独立启动**（同一个 `DSH_HOME` 是不允许双开的）。
- **身份一经分配就不变、不压缩、不重用**：删掉 `-2` 之后新来的那份拿 `-3`，绝不顶替；账本里留墓碑（`rdsh state show` 可查）。
- **不替你选**：`rdsh run 0.1.6-alpha.1` 在同版本有多份时会**报错并列出各次号**，要用 `0.1.6-alpha.1-2` 这种全名点名。
- 快照按**键**归档（`$BACKUP_ROOT/snapshots/<键>/`），所以两份的备份不会混。

## 平台与目标

- **目标平台**：Linux + `bash` 4+ + POSIX `coreutils` + `systemd --user` + `git`。核心机制**结构性**依赖它们：`ss` + `/proc` 真相层、`systemd-run` 逃逸舱、POSIX 软链、同文件系统 `mv` 的原子语义。
- **非目标**：Windows（移植等于重写，且会丢掉全部"实机实测"的证据基础）；Rust/Go 重写（当前 ROI 低）。但内核在设计上向声明式靠拢——状态文件即期望状态，命令即 reconcile——将来真要换实现形态，内核不用动。

## 安全设计（原则 P1）

1. **只检测、只留痕、只放行** —— 不替用户做不可逆决定，也不阻止用户做。
2. **默认永不 `rm`** —— 所有"删除"都先 `mv` 进回收站（`rdsh trash`），条目带清单与还原命令。
   **唯一的真删**是 `rdsh du --purge`，五道约束：必须显式给类别 / 备份与 fetch 类必须给 `--older-than` / 没有 `--yes` 只预览 / 回收项小于 `RDSH_TRASH_KEEP_DAYS` 天要 `--force` / 路径必须在白名单内（回收站·备份·注册表陈旧·fetch 临时）。
3. **幂等 + `--dry-run`** —— 任何写操作都能安全重跑；不覆盖已有数据，冲突只警告。
4. **每个动作留证据** —— 备份目录带还原说明，基线进 `回退基线.md`，探针出报告。
5. **不用 `pkill/pgrep -f`** —— 重启脚本只对 `ss` 给出的端口 owner PID 发 `SIGTERM`，且发信号前核对进程归属。

## 已知限制（诚实边界）

- **检出放在 `MANAGE_ROOT` 下**（默认 `$BASE/rdsh`；经典 `$BASE/dsh` 自动回退）。未显式配置、且 `$BASE/rdsh` 不是本工具所在处时，`MANAGE_ROOT` 会回退到**脚本自身目录**——所以 `git clone` 到任意目录后可直接运行，检出也会落在那里（已被 `.gitignore` 忽略）。要换位置用 `rdsh base <路径>` 或设 `RDSH_MANAGE_ROOT`。
- **写功能冒烟要连配置一起隔离**：`RDSH_CONFIG` 若被环境注入、或 `$BASE/rdsh` 里没有 `Rdsh.sh`（触发自定位回退），"只换 HOME"的隔离测试仍会打到真机。`tools/smoke-state.sh` 演示了正确做法。
- **状态账本首次使用要播种**：0.4.0 之前装的机器没有账本，`rdsh state list` 会提示 `--init`；未播种时 `rdsh list` 的角色列显示 `-`（不报错）。
- `plugin-sync` 优先按 **构建记录**（`.build-record.json`：source/builtAt/checksum）判断方向；记录缺失/校验和不符才回退 mtime 并提示。构建脚本已写记录；现有未重建插件尚无记录。
- 插件权威副本「谁最新」目前由人（或 `--adopt`）决定，**没有自动构建流水线**。
- `rdsh fetch` 依赖 GitHub；网络不畅时可能失败（`--list` 有 10 分钟磁盘缓存与 `git ls-remote` 回退）。
- `settings.yaml` 是**每版本一份真文件**（顶层键随 schema 变，故不做稳定根软链）；跨版本用 `rdsh settings carry` **schema 感知携带**（`migrate.sh` 第 4.5 步自动调用），并在账本里登记路径与 sha 指纹（`rdsh settings show` 能看出漂移）。
- 没有功能级测试套件；CI 做 `bash -n`、干净 HOME 下的 `--help` 冒烟、可移植性冒烟，外加 **shellcheck（error 级阻塞、warning 级咨询）**。已知 warning 族见 `docs/路线图.md`。
- 本仓库脚本为**内部实测版整理而来**，非从零设计的通用软件。

## 文档

- [`docs/架构.md`](docs/架构.md) —— 三层资产模型、单一旋钮、软链与权威副本
- [`docs/路线图.md`](docs/路线图.md) —— 待做事项（P0/P1/P2）
- [`docs/故障手册.md`](docs/故障手册.md) —— 常见故障与处置
- [`docs/升级与回退指南.md`](docs/升级与回退指南.md) —— **升级/回退的逐条命令、检查单、验收清单、演练**

## 维护者：本机工作目录 ↔ 发布仓库

> **附属**，完整说明见 [`docs/附属/publish.sh.md`](docs/附属/publish.sh.md)。
> 维护者把本机白名单脚本集中进发布仓库（搬运前跑隐私守卫）。

## 许可证

**[MIT](LICENSE)**（2026-09-19 由「暂不加」改为 MIT）。可自由使用、修改、分发、商用，只需保留版权与许可声明。

> 将来若把 `dsh-patches/`（补丁派生于 MIT 的上游 DSH）随「我的 dsh」仓库发布，需随附上游的版权与许可声明（MIT 兼容）。

## 来源

脚本头部的日期即实测日期；全部逻辑来自一台长期运行的 DSH 工作机上的真实升级与故障处置。
| [`plugins.d/rdsh-dvd.py`](docs/附属/rdsh-dvd.py.md) | 通用 DVD±R/RW 数据刻录 + rdsh 数据备份（默认 dry-run） | `rdsh dvd …` |
