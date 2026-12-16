#!/bin/bash
# =============================================================================
# rdsh 模组：runtime — 路径解析、日志、外部能力发现、模组加载与派发内核
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=runtime
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=路径解析、日志、外部能力发现、模组加载与派发内核
# rdsh-module: end

# ---------------- 根目录解析：单一旋钮 BASE（可被环境变量/配置文件覆盖） ----------------
# 优先级：环境变量 > 配置文件 > 默认。
# 配置文件（默认 ~/.config/rdsh/config，可用 RDSH_CONFIG 指定）——纯 KEY=VALUE，**不 source**：
#     BASE=$HOME/Mapp                # 唯一旋钮：$BASE/dsh 放检出、$BASE/.dsh 放数据
#     # 需要时可逐项覆盖：MANAGE_ROOT= / DATA_ROOT= / BACKUP_ROOT= / SHARED_ROOT= / LOG_DIR= / STATE_ROOT=
# 例：BASE=$HOME → 检出在 ~/dsh、数据在 ~/.dsh、备份在 ~/.dsh-backup
RDSH_CONFIG="${RDSH_CONFIG:-$HOME/.config/rdsh/config}"
cfg_get() {  # <KEY> → 配置文件里的值（去引号、展开 ~）；没有则空
  [ -f "$RDSH_CONFIG" ] || return 0
  local v
  v=$(sed -nE "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*(.*)$/\1/p" "$RDSH_CONFIG" | tail -1)
  v="${v%\"}"; v="${v#\"}"; v="${v%\'}"; v="${v#\'}"
  case "$v" in "~") v="$HOME" ;; "~/"*) v="$HOME/${v#\~/}" ;; esac
  printf '%s' "$v"
}
expand() {  # 展开开头的 ~
  case "$1" in "~") printf '%s' "$HOME" ;; "~/"*) printf '%s' "$HOME/${1#\~/}" ;; *) printf '%s' "$1" ;; esac
}

BASE="$(expand "${RDSH_BASE:-$(cfg_get BASE)}")"; [ -n "$BASE" ] || BASE="$HOME/Mapp"
_manage="$(expand "${RDSH_MANAGE_ROOT:-$(cfg_get MANAGE_ROOT)}")"
_data="$(expand "${RDSH_DATA_ROOT:-$(cfg_get DATA_ROOT)}")"
_backup="$(expand "${RDSH_BACKUP_ROOT:-$(cfg_get BACKUP_ROOT)}")"
_shared="$(expand "${RDSH_SHARED_HOME:-$(cfg_get SHARED_ROOT)}")"
_logdir="$(expand "${DSH_LOG_DIR:-$(cfg_get LOG_DIR)}")"
_run="$(expand "${RDSH_RUN_DIR:-$(cfg_get RUN_DIR)}")"
_dbg="$(expand "${RDSH_DEBUG_ROOT:-$(cfg_get DEBUG_ROOT)}")"
_state="$(expand "${RDSH_STATE_ROOT:-$(cfg_get STATE_ROOT)}")"
_trash="$(expand "${RDSH_TRASH:-$(cfg_get TRASH_ROOT)}")"
_patches="$(expand "${RDSH_PATCHES:-$(cfg_get PATCHES)}")"
_mydsh="$(expand "${RDSH_MYDSH_REPO:-$(cfg_get MYDSH_REPO)}")"
_plugin="$(expand "${RDSH_PLUGIN_ROOT:-$(cfg_get PLUGIN_ROOT)}")"

MANAGE_ROOT="${_manage:-$BASE/rdsh}"
# 经典布局兼容：未显式配置时，若 $BASE/rdsh 没有 Rdsh.sh 而 $BASE/dsh 有，用经典的 $BASE/dsh。
# （2026-10-11：新布局收敛到 $BASE/{rdsh,.dsh-suite,Archive}，故默认改为 rdsh；老布局自动回退。）
if [ -z "$_manage" ] && [ ! -f "$MANAGE_ROOT/Rdsh.sh" ] && [ -f "$BASE/dsh/Rdsh.sh" ]; then MANAGE_ROOT="$BASE/dsh"; fi
# 可移植性回退：仍未找到时，改用脚本自身目录，这样 `git clone` 到任意目录后可直接跑。
if [ -z "$_manage" ] && [ ! -f "$MANAGE_ROOT/Rdsh.sh" ]; then
  _self_dir="$(dirname "$(readlink -f "$0")")"
  if [ -f "$_self_dir/Rdsh.sh" ]; then MANAGE_ROOT="$_self_dir"; fi
fi
DATA_ROOT="${_data:-$BASE/.dsh-suite/data}"
BACKUP_ROOT="${_backup:-$BASE/.dsh-suite/backup}"
SHARED_ROOT="${_shared:-$BASE/.dsh-suite/shared}"
MAP_FILE="$MANAGE_ROOT/.map"
LEGACY_HOME="$HOME/.dsh"                 # 旧单根布局：bootstrap 模板 + 模式3的默认数据位置
WEB_LOG="${DSH_WEB_LOG:-1}"               # 1=dsh web 控制台输出同时落盘（事后可查插件/监听器报错）；0=关闭
LOG_DIR="${_logdir:-$BASE/.dsh-suite/logs}"     # 启动日志目录（内含访问 token，故目录 700 / 文件 600）
RUN_DIR="${_run:-$BASE/.dsh-suite/run}"   # 实例注册表（注解层；真相仍是 ss + /proc）
INSTANCES_DIR="$RUN_DIR/instances"        # 每实例一份 <端口>.kv
WEB_PORT="${DSH_WEB_PORT:-3080}"          # 默认监听端口；run/start 的 --port 可覆写
STOP_TIMEOUT="${DSH_STOP_TIMEOUT:-30}"    # rdsh stop 等端口释放的上限秒数
STOP_DELAY="${DSH_STOP_DELAY:-3}"         # 自杀式停止时留给调用方落盘的秒数
LAUNCH_TIMEOUT="${DSH_LAUNCH_TIMEOUT:-90}" # 后台启动后等端口就绪的上限秒数
NO_OPEN="${DSH_NO_OPEN:-0}"               # 1=不给 dsh 传 --no-open 的反面：1 表示传 --no-open（不开浏览器）
DEBUG_ROOT="${_dbg:-$BASE/.dsh-suite/debug}" # 调试环境根：<id>.env 清单 + <id>/ 就是干净 DSH_HOME
# 状态账本（唯一权威）：回答"谁是什么角色"。此前三份手写状态（检出里的 .installed、
# 实例注册表、$BACKUP_ROOT/回退基线.md）会漂移；现在收成一处，其余是它的回声/视图。
STATE_ROOT="${_state:-$BASE/.dsh-suite/state}"
STATE_KV="$STATE_ROOT/versions.kv"        # 当前真值（本工具唯一可写状态源）
STATE_JOURNAL="$STATE_ROOT/journal.log"   # 只追加的事件流水（审计）
STATE_HISTORY="$STATE_ROOT/回退基线-历史.md" # 迁移期手写历史的留档（首次 --init 时移入）
BASELINE_MD="$BACKUP_ROOT/回退基线.md"     # 人读视图：由上面三者生成，不再手写
# 回收站（"永不 rm" 的落点）。**默认与 BASE 同一文件系统**：跨设备 mv 会退化成"复制+删除"，
# 慢且需要额外空间；旧默认 /tmp 还可能是 tmpfs（≈内存），搬 GB 级目录有 OOM 风险。
TRASH_ROOT="${_trash:-$BASE/.dsh-suite/trash}"
TRASH_INDEX="$TRASH_ROOT/index.log"        # 只追加的回收流水
TRASH_KEEP_DAYS="${RDSH_TRASH_KEEP_DAYS:-7}" # 小于这个天数的回收项，purge 需要 --force
PATCHES_ROOT="${_patches:-$BASE/.dsh-suite/patches}"   # 补丁仓（与 patch-manager.sh 同默认）
PLUGIN_ROOT="${_plugin:-$BASE/.dsh-suite/plugins}"      # 插件权威副本（与 plugin-sync.sh 同默认）
SNAP_ROOT="$BACKUP_ROOT/snapshots"               # 增量快照根（每版本一目录，内含各时间戳快照）
STATE_SNAP_ROOT="$BACKUP_ROOT/state-snapshots"   # 状态账本的本地快照（按用户裁定：state 只本地备份，不进仓）
MYDSH_REPO="${_mydsh:-}"                         # 「我的 dsh」本地克隆路径（restore --from 可省）
# 调用期覆盖（由 --debug <id> 设置）：让 launch_* 用调试环境的 home / 登记 kind=debug
ENTRY_HOME_OVERRIDE=""
INSTANCE_KIND="real"
INSTANCE_ID=""
DEBUG_MODE=0
AUTO_INSTALL="${RDSH_AUTO_INSTALL:-1}"    # 1=启动时检出缺依赖自动安装；0=只提示
REMOTE_URL="${RDSH_REMOTE:-https://github.com/deepseek-ai/deepseek-harness.git}"
TAG_PREFIX="${RDSH_TAG_PREFIX:-dsh-v}"    # 远端 tag 命名：dsh-v<版本>

log()  { printf '\033[1;34m[rdsh]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[rdsh!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[rdsh!]\033[0m %s\n' "$*" >&2; exit 1; }
# ---- 转发给附属脚本（统一入口）----
# 为什么需要它：原来是裸 `exec "$MANAGE_ROOT/x.sh"`；脚本缺失时 bash 直接报
# "没有那个文件或目录" + rc=127，分不清是 rdsh 的问题还是环境的问题（2026-10-08 调查发现）。
rdsh_export_roots() {  # 把已解析的根交给子进程（附属脚本/外部能力不必再各解析一遍）
  export RDSH_CONFIG RDSH_BASE BASE MANAGE_ROOT DATA_ROOT BACKUP_ROOT SHARED_ROOT \
         LOG_DIR RUN_DIR STATE_ROOT TRASH_ROOT PLUGIN_ROOT PATCHES_ROOT DEBUG_ROOT
}

forward_script() {  # <脚本绝对路径> [参数…]
  local s="$1"; shift
  if [ ! -f "$s" ]; then
    die "附属脚本不存在：$s
  常见原因：部署目录不完整（例如只拷贝了 Rdsh.sh），或 BASE/MANAGE_ROOT 指向不对。
  排查：rdsh base（看根）、rdsh doctor（看环境）、确认该文件是否存在。"
  fi
  [ -x "$s" ] || die "附属脚本不可执行：$s（先执行 chmod +x \"$s\"）"
  rdsh_export_roots
  exec "$s" "$@"
}

# ---------------- 外部能力：第三方接入点（2026-10-08 起，接口版本 1）----------------
# 约定（一句话）：把**可执行文件**放进该目录，它就是一个外部能力。
#   1) 它执行 `<文件> --manifest`，输出：
#        · 可选一行 `iface=<数字>`（接口版本，默认 1）
#        · 若干**与内置同格式**的能力行（6 字段，`|` 分隔）：id|子命令|参数|风险|默认参数|简介
#   2) 主脚本发现它 → 聚合进 `rdsh bridge --spec`（dsh 侧因此自动多出对应工具）与 `rdsh help`；
#   3) `rdsh <子命令>` 命中它时被调用，调用时**显式传环境**（见 plugin_env），
#      所以外部能力**不需要自己再解析一遍根目录**（老脚本里这件事被复制了 7 遍）。
#   4) 失败一律**明确报错**：不存在 / 不可执行 / manifest 读不到或为空 / 接口版本不符 / id 撞名。
RDSH_PLUGINS_DIR="${RDSH_PLUGINS_DIR:-$MANAGE_ROOT/plugins.d}"
PLUGIN_IFACE_EXPECTED=1

plugin_files() {
  [ -d "$RDSH_PLUGINS_DIR" ] || return 0
  find "$RDSH_PLUGINS_DIR" -maxdepth 1 -type f -perm -u+x 2>/dev/null | sort
}

plugin_manifest_of() {  # <文件> → 打印它的 manifest（失败即 die，绝不静默跳过）
  local f="$1" out="" rc=0
  [ -x "$f" ] || die "外部能力不可执行：$f"
  out="$("$f" --manifest 2>&1)"; rc=$?
  [ "$rc" = "0" ] || die "外部能力 $(basename "$f") 的 --manifest 退出码 $rc，读不到能力清单
  它打印的是：$(printf '%s' "$out" | tail -3 | tr '\n' ' ')"
  [ -n "$out" ] || die "外部能力 $(basename "$f") 的 --manifest 没有任何输出（"没输出"不能当成"没有能力"）"
  printf '%s\n' "$out"
}

plugin_iface_check() {  # 接口版本握手（不匹配 → 拒绝加载）
  local f row v
  for f in $(plugin_files); do
    row="$(plugin_manifest_of "$f" | grep -m1 '^iface=' || true)"
    v="${row#iface=}"; v="$(printf '%s' "${v:-1}" | tr -d '[:space:]')"; [ -n "$v" ] || v=1
    [ "$v" = "$PLUGIN_IFACE_EXPECTED" ] || die "外部能力 $(basename "$f") 声明接口版本 $v，本机 rdsh 期望 $PLUGIN_IFACE_EXPECTED
  → 拒绝加载。要么升级该能力，要么升级 rdsh（两边接口要一致）。"
  done
}

plugin_rows() {  # 聚合所有外部能力的能力行（含字段数校验）
  local f out row nf
  for f in $(plugin_files); do
    out="$(plugin_manifest_of "$f")"
    while IFS= read -r row; do
      case "$row" in ''|'#'*|iface=*) continue ;; esac
      nf="$(printf '%s' "$row" | awk -F'|' '{print NF}')"
      [ "$nf" = "6" ] || die "外部能力 $(basename "$f") 的能力行不是 6 字段（实际 $nf）：$row
  → 字段里不能出现 '|'；格式见 $RDSH_PLUGINS_DIR/README.md"
      printf '%s\n' "$row"
    done <<< "$out"
  done
}

plugin_env() {  # <能力 id> —— 把**已解析**的环境显式交给外部能力
  export RDSH_CALLER="cli"
  export RDSH_PLUGIN_ID="$1"
  export RDSH_IFACE_VERSION="$PLUGIN_IFACE_EXPECTED"
  export RDSH_SPEC_VERSION="$BRIDGE_SPEC_VERSION"
  export RDSH_BASE="$BASE"
  export RDSH_MANAGE_ROOT="$MANAGE_ROOT"
  export RDSH_DATA_ROOT="$DATA_ROOT"
  export RDSH_BACKUP_ROOT="$BACKUP_ROOT"
  export RDSH_SHARED_ROOT="$SHARED_ROOT"
  export RDSH_STATE_ROOT="$STATE_ROOT"
  export RDSH_JOURNAL="$STATE_JOURNAL"
  export RDSH_PATCHES_ROOT="$PATCHES_ROOT"
  export RDSH_PLUGIN_ROOT="$PLUGIN_ROOT"
  export RDSH_LOG_DIR="$LOG_DIR"
  export RDSH_VERSION="${RDSH_VERSION:-2.3.1}"
  export RDSH_MODULE_IFACE="${RDSH_MODULE_IFACE:-2}"
  export RDSH_EXEC_IFACE="${RDSH_EXEC_IFACE:-1}"
  export RDSH_MODULE_DIR="${RDSH_MODULE_DIR:-$MANAGE_ROOT/modules}"
  export RDSH_MODULE_LOCAL="${RDSH_MODULE_LOCAL:-$BASE/.dsh-suite/modules}"
}

plugin_dispatch() {  # <子命令> [参数…] → 命中则 exec（不返回）；没命中返回 1
  local sub="${1:-}" f out row rid rest rsc
  [ -n "$sub" ] || return 1
  for f in $(plugin_files); do
    out="$(plugin_manifest_of "$f")"
    while IFS= read -r row; do
      case "$row" in ''|'#'*|iface=*) continue ;; esac
      rid="${row%%|*}"; rest="${row#*|}"; rsc="${rest%%|*}"
      if [ "$rsc" = "$sub" ] || [ "${rsc%% *}" = "$sub" ]; then
        printf '\033[1;34m[rdsh]\033[0m 外部能力：%s（%s，来自 %s）\n' "$sub" "$rid" "$(basename "$f")" >&2
        plugin_env "$rid"
        shift
        exec "$f" "$@"
      fi
    done <<< "$out"
  done
  return 1
}

has_tty() { [ -t 0 ] || [ "${DSH_MENU:-0}" = "1" ]; }
SELF="$(readlink -f "$0" 2>/dev/null || printf '%s' "$0")"   # 自杀式停止时要把自己投递到 systemd 单元

read_version() {  # 检出根 -> 版本号（package.json 优先，否则用目录名）
  local dir="$1" v=""
  if [ -f "$dir/package.json" ]; then
    v=$(grep -m1 '"version"' "$dir/package.json" | sed -E 's/.*"version"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/' || true)
  fi
  [ -n "$v" ] && printf '%s' "$v" || printf '%s' "$(basename "$dir")"
}


# =============================================================================
# 模组化内核（规范 v2，2026-12-08）
# 设计要点：
#   * 主脚本只做 bootstrap；本文件是「运行时模组」，负责根解析、清单、加载、派发。
#   * 内置模组（shell）随仓库分发，**全部载入**后才派发；命令→模组来自各文件头的
#     `# rdsh-module:` 清单，不再维护第二份命令表。
#   * 外部模组（exec）装在 $RDSH_MODULE_LOCAL/<id>/<ver>/，清单是 module.json；
#     不 source、只 exec —— 网络来的代码绝不进主进程。
# =============================================================================
RDSH_VERSION="2.3.1"
RDSH_MODULE_IFACE=2
RDSH_EXEC_IFACE=1
RDSH_MODULE_DIR="${RDSH_MODULE_DIR:-${RDSH_SELF_DIR:-$MANAGE_ROOT}/modules}"
RDSH_MODULE_LOCAL="${RDSH_MODULE_LOCAL:-$BASE/.dsh-suite/modules}"
RDSH_MODULE_INDEX_CACHE="${RDSH_MODULE_INDEX_CACHE:-$RDSH_MODULE_LOCAL/index-cache}"
RDSH_MODULE_SOURCES_FILE="${RDSH_MODULE_SOURCES_FILE:-${XDG_CONFIG_HOME:-$HOME/.config}/rdsh/module-sources}"
RDSH_MODULE_INDEX_DEFAULT="${RDSH_MODULE_INDEX_DEFAULT:-https://raw.githubusercontent.com/StrangeRedStone/rdsh/main/index.json}"

declare -gA RD_MOD_FILE=() RD_MOD_KIND=() RD_MOD_VERSION=() RD_MOD_IFACE=() RD_MOD_SUMMARY=() RD_MOD_DSH=() RD_MOD_RDSH=()
declare -gA RD_CMD_HANDLER=() RD_CMD_MODULE=() RD_CMD_GROUP=() RD_CMD_PRIMARY=()
declare -ga RD_MOD_ORDER=()
RD_MODULES_LOADED=0

# ---- 语义化版本：只支持本规范用到的子集（>= <= > < = 逗号 AND；* / 空 = 不限） ----
version_cmp() {  # <a> <b> → -1 / 0 / 1
  local a="$1" b="$2"
  [ "$a" = "$b" ] && { printf '0'; return 0; }
  local first
  first="$(printf '%s\n%s\n' "$a" "$b" | sort -V | head -1)"
  [ "$first" = "$a" ] && printf -- '-1' || printf '1'
}

version_in_range() {  # <版本> <范围> → 0/1
  local v="$1" range="${2:-}" part op bound c
  range="$(printf '%s' "$range" | tr -d '[:space:]')"
  [ -z "$range" ] || [ "$range" = "*" ] && return 0
  local IFS=','
  for part in $range; do
    op=""
    case "$part" in
      ">="*) op=">="; bound="${part#>=}" ;;
      "<="*) op="<="; bound="${part#<=}" ;;
      ">"*)  op=">";  bound="${part#>}" ;;
      "<"*)  op="<";  bound="${part#<}" ;;
      "="*)  op="=";  bound="${part#=}" ;;
      *)     op="=";  bound="$part" ;;
    esac
    [ -n "$bound" ] || return 1
    c="$(version_cmp "$v" "$bound")"
    case "$op" in
      ">=") [ "$c" != "-1" ] || return 1 ;;
      "<=") [ "$c" != "1" ]  || return 1 ;;
      ">")  [ "$c" = "1" ]   || return 1 ;;
      "<")  [ "$c" = "-1" ]  || return 1 ;;
      "=")  [ "$c" = "0" ]   || return 1 ;;
    esac
  done
  return 0
}

# ---- 可下载清单的统一展示窗口（2026-12-08 用户定） ----
# fetch 的版本列、module 的索引/搜索共用：默认最近 20 条，--limit N / --all 可放宽。
rdsh_list_default_limit() { printf '%s' "${RDSH_LIST_LIMIT:-20}"; }
rdsh_list_check_limit() {
  case "$1" in ''|*[!0-9]*) die "条数必须是正整数：$1" ;; esac
  [ "$1" -ge 1 ] || die "条数必须 >= 1：$1"
}
rdsh_list_footer() {  # <显示条数> <匹配总数> <名词>
  local shown="$1" total="$2" noun="${3:-项}"
  if [ "$total" -eq 0 ]; then printf '  没有匹配的%s。\n' "$noun"; return 0; fi
  printf '  显示 %s / %s 个%s' "$shown" "$total" "$noun"
  [ "$shown" -lt "$total" ] && printf '（--limit N 或 --all 查看更多）'
  printf '\n'
}

# ---- 清单读取 ----
module_manifest_lines() { sed -n 's/^# rdsh-module:[[:space:]]*//p' "$1" 2>/dev/null; }

module_manifest_field() {  # <文件> <键> → 首值
  local f="$1" key="$2" line v=""
  while IFS= read -r line; do
    case "$line" in "$key="*) v="${line#*=}"; break ;; esac
  done < <(module_manifest_lines "$f")
  printf '%s' "$v"
}

module_cmd_register() {  # <模组id> <名字|别名> <处理器>
  local mid="$1" names="$2" handler="$3" n first
  first="${names%%|*}"
  local IFS='|'
  for n in $names; do
    [ -n "$n" ] || continue
    case "$n" in
      [a-z]*) : ;;
      *) die "非法命令名：$n（只允许小写字母开头、a-z0-9-）" ;;
    esac
    if [ -n "${RD_CMD_HANDLER[$n]:-}" ]; then
      die "命令撞名：$n（模组 ${RD_CMD_MODULE[$n]} 与 $mid）
  → 内置模组之间、内置与外部模组之间都不允许同名；外部模组请用 x- 前缀。"
    fi
    RD_CMD_HANDLER[$n]="$handler"
    RD_CMD_MODULE[$n]="$mid"
    RD_CMD_GROUP[$n]="$names"
    RD_CMD_PRIMARY[$n]="$first"
  done
}

rdsh_module_register_shell() {  # <文件>
  local f="$1" id kind ver iface summary dshreq rdshreq line spec names handler
  id="$(module_manifest_field "$f" id)"
  kind="$(module_manifest_field "$f" kind)"; kind="${kind:-shell}"
  ver="$(module_manifest_field "$f" version)"
  iface="$(module_manifest_field "$f" iface)"
  summary="$(module_manifest_field "$f" summary)"
  dshreq="$(module_manifest_field "$f" dsh)"
  rdshreq="$(module_manifest_field "$f" rdsh)"
  [ -n "$id" ] || die "模组清单缺少 id：$f"
  [ "$kind" = "shell" ] || die "内置模组只允许 kind=shell：$f（$id）"
  [ -n "$ver" ] || die "模组清单缺少 version：$f（$id）"
  if [ "$iface" != "$RDSH_MODULE_IFACE" ]; then
    die "模组 $id 声明 iface=$iface，本机 rdsh 期望 $RDSH_MODULE_IFACE
  → 拒绝加载。要么升级该模组，要么升级 rdsh（两边接口必须一致）。"
  fi
  if [ -n "$rdshreq" ] && ! version_in_range "$RDSH_VERSION" "$rdshreq"; then
    die "模组 $id 要求 rdsh $rdshreq，本机是 $RDSH_VERSION → 拒绝加载。"
  fi
  if [ -n "${RD_MOD_FILE[$id]:-}" ]; then die "模组 id 撞名：$id（$f 与 ${RD_MOD_FILE[$id]}）"; fi
  RD_MOD_FILE[$id]="$f"; RD_MOD_KIND[$id]="shell"; RD_MOD_VERSION[$id]="$ver"
  RD_MOD_IFACE[$id]="$iface"; RD_MOD_SUMMARY[$id]="${summary:-（无简介）}"
  RD_MOD_DSH[$id]="$dshreq"; RD_MOD_RDSH[$id]="$rdshreq"
  RD_MOD_ORDER+=("$id")
  while IFS= read -r line; do
    case "$line" in
      command=*)
        spec="${line#command=}"; names="${spec%:*}"; handler="${spec##*:}"
        module_cmd_register "$id" "$names" "$handler"
        ;;
    esac
  done < <(module_manifest_lines "$f")
}

rdsh_module_register_exec() {  # <安装根>/<id>/<ver>/module.json
  local mf="$1" id kind ver iface summary dshreq rdshreq bin cmd
  command -v jq >/dev/null 2>&1 || { warn '外部模组需要 jq 才能读取 module.json；已跳过' >&2; return 0; }
  id="$(jq -r '.id // empty' "$mf" 2>/dev/null)"; [ -n "$id" ] || return 0
  kind="$(jq -r '.kind // "exec"' "$mf")"
  [ "$kind" = "exec" ] || { warn "模组 $id 的 kind=$kind 不是 exec，跳过" >&2; return 0; }
  ver="$(jq -r '.version // empty' "$mf")"
  iface="$(jq -r '.iface // 1' "$mf")"
  summary="$(jq -r '.summary // "（无简介）"' "$mf")"
  dshreq="$(jq -r '.dsh // empty' "$mf")"
  rdshreq="$(jq -r '.rdsh // empty' "$mf")"
  [ "$iface" = "$RDSH_EXEC_IFACE" ] || { warn "外部模组 $id 声明 iface=$iface，期望 $RDSH_EXEC_IFACE → 跳过" >&2; return 0; }
  if [ -n "$rdshreq" ] && ! version_in_range "$RDSH_VERSION" "$rdshreq"; then
    warn "外部模组 $id 要求 rdsh $rdshreq，本机 $RDSH_VERSION → 跳过" >&2; return 0
  fi
  bin="$(jq -r '.bin // empty' "$mf")"
  case "$bin" in /*) ;; *) [ -n "$bin" ] && bin="$(dirname "$mf")/$bin" ;; esac
  [ -n "$bin" ] || bin="$(find "$(dirname "$mf")/bin" -maxdepth 1 -type f -perm -u+x 2>/dev/null | head -1)"
  [ -n "$bin" ] && [ -x "$bin" ] || { warn "外部模组 $id 的可执行文件缺失：$bin" >&2; return 0; }
  if [ -n "${RD_MOD_FILE[$id]:-}" ]; then warn "外部模组 id 与内置撞名，忽略：$id" >&2; return 0; fi
  RD_MOD_FILE[$id]="$mf"; RD_MOD_KIND[$id]="exec"; RD_MOD_VERSION[$id]="$ver"
  RD_MOD_IFACE[$id]="$iface"; RD_MOD_SUMMARY[$id]="$summary"
  RD_MOD_DSH[$id]="$dshreq"; RD_MOD_RDSH[$id]="$rdshreq"
  RD_MOD_ORDER+=("$id")
  while IFS= read -r cmd; do
    [ -n "$cmd" ] || continue
    if [ -n "${RD_CMD_HANDLER[$cmd]:-}" ]; then
      warn "外部模组 $id 的命令 $cmd 与 ${RD_CMD_MODULE[$cmd]} 撞名 → 忽略该命令" >&2
      continue
    fi
    RD_CMD_HANDLER[$cmd]="@exec:$bin"
    RD_CMD_MODULE[$cmd]="$id"
    RD_CMD_GROUP[$cmd]="$cmd"
    RD_CMD_PRIMARY[$cmd]="$cmd"
  done < <(jq -r '.commands[]? // empty' "$mf" 2>/dev/null)
}

rdsh_module_load_all() {
  [ "$RD_MODULES_LOADED" = "1" ] && return 0
  local f
  # 1) 解析内置清单（不执行模组代码）
  for f in "$RDSH_MODULE_DIR"/*.sh; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = "00-runtime.sh" ] && continue
    rdsh_module_register_shell "$f"
  done
  # 2) 载入内置模组（全部；命令间可自由互相调用）
  for f in "$RDSH_MODULE_DIR"/*.sh; do
    [ -f "$f" ] || continue
    [ "$(basename "$f")" = "00-runtime.sh" ] && continue
    # shellcheck disable=SC1090
    . "$f" || die "模组载入失败：$f"
  done
  # 3) 已安装的外部模组（只读 module.json，不执行）
  if [ -d "$RDSH_MODULE_LOCAL" ]; then
    while IFS= read -r f; do
      [ -n "$f" ] && rdsh_module_register_exec "$f"
    done < <(find -L "$RDSH_MODULE_LOCAL" -mindepth 3 -maxdepth 3 -name module.json -path '*/current/*' 2>/dev/null | sort)
  fi
  RD_MODULES_LOADED=1
}

rd_cmd_resolve() {  # <命令> → 处理器；没有则 rc=1
  local c="${1:-}"
  [ -n "$c" ] && [ -n "${RD_CMD_HANDLER[$c]:-}" ] && { printf '%s' "${RD_CMD_HANDLER[$c]}"; return 0; }
  return 1
}

# ---- 派发 ----
rdsh_run_handler() {  # <处理器> <命令名> <参数…>
  local h="$1" cmd="$2"; shift 2
  case "$h" in
    @exec:*)
      local bin="${h#@exec:}" id="${RD_CMD_MODULE[$cmd]:-}"
      plugin_env "$id"
      exec "$bin" "$@"
      ;;
    \!*)
      forward_script "$MANAGE_ROOT/${h#!}" "$@"
      ;;
    *)
      "$h" "$@"
      ;;
  esac
}

rdsh_boot() {
  local cmd="${1:-start}" _h=""
  rdsh_module_load_all
  _h="$(rd_cmd_resolve "$cmd" 2>/dev/null || true)"
  # 外部模组（exec）不依赖检出清单；其余命令按需预载，纯工具命令在空基目录下也能跑
  if [ -n "$_h" ] && [ "${_h#@exec:}" != "$_h" ]; then
    :
  else
    case "$cmd" in
      base|fetch|help|-h|--help|version|--version|-V|doctor|scan|secrets|bridge|plugins|plugin|selfcheck|check|selfupdate|self-update|module|mod|index|search ) : ;;
      restart|state|du|trash|trashcan|restore|retire|settings|setting|uninstall|wake|compat ) ALLOW_NO_ENTRIES=1; load_map; collect_entries; sort_entries ;;
      * ) load_map; collect_entries; sort_entries ;;
    esac
  fi
  if [ -z "$cmd" ]; then
    shift || true; cmd_start "$@"
  elif [ "$cmd" = "--dry-run" ] || [ "$cmd" = "-n" ]; then
    cmd_start "$@"
  elif [ "$cmd" = "help" ] || [ "$cmd" = "-h" ] || [ "$cmd" = "--help" ]; then
    shift || true; cmd_help "$@"
  elif [ "$cmd" = "version" ] || [ "$cmd" = "--version" ] || [ "$cmd" = "-V" ]; then
    printf 'rdsh %s（模块 iface %s，外部能力 iface %s，模组目录 %s）\n' \
      "$RDSH_VERSION" "$RDSH_MODULE_IFACE" "$RDSH_EXEC_IFACE" "$RDSH_MODULE_DIR"
  else
    if [ -n "$_h" ]; then
      shift || true
      rdsh_run_handler "$_h" "$cmd" "$@"
    else
      plugin_dispatch "$@" || cmd_start "$@"   # 其余参数一律当作 start 的目标
    fi
  fi
}

# 被投递到 systemd 单元执行时（自杀式停止），输出统一落盘，事后可查
if [ -n "${DSH_STOP_LOG:-}" ]; then
  exec >>"$DSH_STOP_LOG" 2>&1
  log "（本次由 systemd 单元执行，日志：$DSH_STOP_LOG）"
fi
