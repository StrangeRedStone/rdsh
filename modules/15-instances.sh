#!/bin/bash
# =============================================================================
# rdsh 模组：instances — 端口/进程/实例注册表与停止原语
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=instances
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=端口/进程/实例注册表与停止原语
# rdsh-module: end

port_listening() {  # [端口] → 0/1
  local p="${1:-$WEB_PORT}"
  command -v ss >/dev/null 2>&1 || return 1
  ss -ltnH "sport = :$p" 2>/dev/null | grep -q .
}
port_busy() { port_listening "${1:-$WEB_PORT}"; }

port_pid() {  # [端口] → owner PID（查不到输出空）；恒返回 0
  local p="${1:-$WEB_PORT}"
  command -v ss >/dev/null 2>&1 || return 0
  ss -ltnpH "sport = :$p" 2>/dev/null | grep -oE 'pid=[0-9]+' | head -1 | cut -d= -f2
  return 0
}

listening_ports() {  # 本机所有监听端口（升序去重）
  command -v ss >/dev/null 2>&1 || return 0
  ss -ltnpH 2>/dev/null | awk '{p=$4; sub(/.*:/,"",p); if (p ~ /^[0-9]+$/) print p}' | sort -un
}

port_free_from() {  # <起始端口> → 从它起第一个空闲端口
  local p="${1:-$WEB_PORT}"
  while port_listening "$p"; do p=$((p+1)); done
  printf '%s' "$p"
}

proc_cwd()     { readlink "/proc/$1/cwd" 2>/dev/null || true; }
proc_cmdline() { tr '\0' ' ' < "/proc/$1/cmdline" 2>/dev/null || true; }
proc_home() {  # 从进程环境取 DSH_HOME（未显式设置则输出空，由调用方按默认处理）
  tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | sed -nE 's/^DSH_HOME=(.*)$/\1/p' | head -1 || true
}
cgroup_unit() {  # 本进程所在"我们自己的" systemd 用户单元名（无则空）—— 只认 dsh-web-* / rdsh-dbg-*
  grep -oE '(dsh-web|rdsh-dbg)-[A-Za-z0-9_.@-]+\.service' /proc/self/cgroup 2>/dev/null | head -1 || true
}

# 归属校验：只承认"我们的 dsh web"——命令行必须是 web 入口，且 cwd 是已管理检出
# 或名字像 dsh 检出（兼容未登记的旧实例）。家规：禁用 pkill/pgrep -f；
# 任何信号/停止动作都必须先过这一关。
is_dsh_web_pid() {  # <pid> → 0/1
  local pid="$1" cwd cmd
  [ -n "$pid" ] && [ -d "/proc/$pid" ] || return 1
  cwd="$(proc_cwd "$pid")"
  [ -n "$cwd" ] || return 1
  cmd="$(proc_cmdline "$pid")"
  case "$cmd" in *"bin.ts web"*|*"dsh web"*) ;; *) return 1 ;; esac
  [ -n "$(entry_by_dir "$cwd")" ] && return 0
  case "$(basename "$cwd")" in *deepseek-harness*) return 0 ;; esac
  return 1
}
port_owner_cwd() {  # [端口] → 该端口上 dsh 实例的工作目录（若有）；恒返回 0
  local p pid; pid="$(port_pid "${1:-$WEB_PORT}")"
  [ -n "$pid" ] && proc_cwd "$pid"
  return 0
}

# ---- 实例注册表：注解层（$RUN_DIR/instances/<端口>.kv） ----
# 真相永远是 ss + /proc；注册表只补 ss 查不到的字段：kind(real|debug)、debug id、
# systemd 单元名、启动日志、启动时间。注册表缺失/过期都不影响识别（过期条目自动退休）。
registry_ports() {  # 注册表里登记过的端口
  [ -d "$INSTANCES_DIR" ] || return 0
  local f
  for f in "$INSTANCES_DIR"/*.kv; do
    [ -f "$f" ] || continue
    basename "$f" .kv
  done
}
registry_get() {  # <端口> <键> → 值（无则空）
  local f="$INSTANCES_DIR/$1.kv"
  [ -f "$f" ] || return 0
  sed -nE "s/^$2=(.*)$/\1/p" "$f" | tail -1
}
registry_put() {  # <端口> <pid> <版本> <检出> <DSH_HOME> <kind> <id> <unit> <日志> [时间]
  local p="$1" f="$INSTANCES_DIR/$1.kv" tmp
  mkdir -p "$INSTANCES_DIR"; chmod 700 "$RUN_DIR" "$INSTANCES_DIR" 2>/dev/null || true
  tmp="$f.tmp.$$"
  { printf 'port=%s\n'    "$1"
    printf 'pid=%s\n'     "$2"
    printf 'ver=%s\n'     "$3"
    printf 'dir=%s\n'     "$4"
    printf 'data=%s\n'    "$5"
    printf 'kind=%s\n'    "${6:-real}"
    printf 'id=%s\n'      "${7:-}"
    printf 'unit=%s\n'    "${8:-}"
    printf 'log=%s\n'     "${9:-}"
    printf 'started=%s\n' "${10:-$(date -Is)}"
  } > "$tmp"
  mv -f "$tmp" "$f"
}
registry_retire() {  # <端口>：把注册表里的死条目挪到 stale/（永不 rm）
  local p="$1" f="$INSTANCES_DIR/$1.kv"
  [ -f "$f" ] || return 0
  mkdir -p "$RUN_DIR/stale"
  mv "$f" "$RUN_DIR/stale/$p-$(date +%s).kv" 2>/dev/null || true
}

# 活实例 = 真相 ∪ 注解。每行：port|pid|ver|dir|data|kind|id|unit|started
instances_live() {  # 真相层：ss + /proc（**测试可用 RDSH_NO_LIVE_INSTANCES=1 关闭**）
  # 为什么要这个缝：`ss` 看的是**真机**，隔离 BASE 的冒烟藏不住它 ——
  # 实测因此把唤醒台账写进了真机 home。测试里请置 RDSH_NO_LIVE_INSTANCES=1。
  if [ "${RDSH_NO_LIVE_INSTANCES:-0}" = "1" ]; then return 0; fi
  local p pid dir data ver kind id unit started f seen="" seen_pids=" "
  for p in $(listening_ports); do
    pid="$(port_pid "$p")"
    [ -n "$pid" ] || continue
    is_dsh_web_pid "$pid" || continue
    # 0.2.1 起 web 进程会再监听 inspector/CDP 端口（如 9230）；同一 pid 只算一个实例。
    case " $seen_pids " in *" $pid "*) continue ;; esac
    seen_pids="$seen_pids$pid "
    dir="$(proc_cwd "$pid")"; data="$(proc_home "$pid")"
    ver="$(read_version "${dir:-/nonexistent}")"
    kind="$(registry_get "$p" kind)"; [ -n "$kind" ] || kind=real
    id="$(registry_get "$p" id)"
    unit="$(registry_get "$p" unit)"
    started="$(registry_get "$p" started)"
    printf '%s|%s|%s|%s|%s|%s|%s|%s|%s\n' "$p" "$pid" "$ver" "$dir" "$data" "$kind" "$id" "$unit" "$started"
    seen="$seen $p"
  done
  # 注册表有、但端口上已不在跑 → 退休（annotation 清理，不 rm）
  for f in $(registry_ports); do
    case " $seen " in *" $f "*) continue ;; esac
    registry_retire "$f"
  done
}

# 端口的"实例身份"（2026-11-01 修 9230 口径不一）：一个 dsh web 进程可能同时听两个端口 ——
# 实例端口（web）与 inspector/CDP 侧信道（0.2.1 起，默认 9230，被占则顺延）。两者都不是"另一个实例"。
# 以前 start 的占用检查把 proc_cwd 当"检出"报出去，于是把侧信道说成"运行中的另一版本"，而 stop
# 查实例表又说"没有这个实例" —— 同一端口两套口径。这里给唯一的判据与唯一的人话描述。
port_instance_identity() {  # <端口> → instance:<端口>|side:<实例端口>|dsh-web:<pid>|other  （恒返回 0）
  local p="$1" pid q
  pid="$(port_pid "$p")"
  [ -n "$pid" ] || { printf 'other'; return 0; }
  # 归属校验前置：只承认"我们的 dsh web"（同 is_dsh_web_pid 的口径）。
  # 没有这一层，注册表里一条 pid 对得上的**普通进程**也会被当成实例 → 报错会撒谎。
  if ! is_dsh_web_pid "$pid"; then printf 'other'; return 0; fi
  # ① 该端口自己就是注册表里的实例端口（pid 对得上）→ instance
  if [ -f "$INSTANCES_DIR/$p.kv" ] && [ "$(registry_get "$p" pid)" = "$pid" ]; then
    printf 'instance:%s' "$p"; return 0
  fi
  # ② 同一 pid 还在别的**已登记**端口上监听 → 那个才是实例，本端口是侧信道
  for q in $(listening_ports); do
    [ "$q" = "$p" ] && continue
    [ "$(port_pid "$q")" = "$pid" ] || continue
    [ -f "$INSTANCES_DIR/$q.kv" ] || continue
    [ "$(registry_get "$q" pid)" = "$pid" ] || continue
    printf 'side:%s' "$q"; return 0
  done
  # ③ 是 dsh web 进程但没在实例表里（旧实例/手工起的）
  printf 'dsh-web:%s' "$pid"
  return 0
}

port_owner_desc() {  # <端口> → 人话：这个端口到底被谁占着（供 start 的报错用）；恒返回 0
  local p="$1" pid ident dir ver rp
  pid="$(port_pid "$p")"
  if [ -z "$pid" ]; then printf '未知（ss 拿不到 owner；可能需要权限）'; return 0; fi
  ident="$(port_instance_identity "$p")"
  case "$ident" in
    side:*)
      rp="${ident#side:}"; dir="$(port_owner_cwd "$rp")"
      printf '实例 %s 的 inspector/CDP 侧信道（同一 pid %s；该实例的检出：%s）—— 它不是独立实例，换端口别用 %s' \
        "$rp" "$pid" "${dir:-未知}" "$p"
      ;;
    instance:*)
      printf '已运行的实例（端口 %s，pid %s）' "${ident#instance:}" "$pid"
      ;;
    dsh-web:*)
      dir="$(proc_cwd "$pid")"; ver="$(read_version "${dir:-/nonexistent}")"
      printf '另一个 dsh web 进程（pid %s，版本 %s，检出 %s），但它没在本实例表里登记' "$pid" "${ver:-未知}" "${dir:-未知}"
      ;;
    *)
      printf '非 dsh 进程（pid %s，cmd：%s）' "$pid" "$(proc_cmdline "$pid" | cut -c1-120)"
      ;;
  esac
  return 0
}

# ---- stop：优雅停止实例（归属校验 + 自杀防护） ----
# 家规：绝不用 pkill/pgrep -f；只对"过得了 is_dsh_web_pid"的进程动手，且绝不强杀（-9）。
proc_ppid() { awk '{print $4}' "/proc/$1/stat" 2>/dev/null || true; }

ancestor_chain_has() {  # <pid> → 0/1：本进程($$)的祖先链里是否有它（自杀检测）
  local want="$1" p=$$ guard=0
  while [ -n "$p" ] && [ "$p" != "0" ] && [ "$p" != "1" ] && [ "$guard" -lt 64 ]; do
    [ "$p" = "$want" ] && return 0
    p="$(proc_ppid "$p")"
    guard=$((guard+1))
  done
  return 1
}

instance_matches() {  # <目标串> <端口> <版本> <检出> <debug id> → 0/1；纯数字只当端口
  local arg="$1" p="$2" ver="$3" dir="$4" id="$5" base
  if [[ "$arg" =~ ^[0-9]+$ ]]; then
    [ "$p" = "$arg" ] && return 0
    return 1
  fi
  [ -n "$id" ] && [ "$arg" = "$id" ] && { return 0; }
  case "$ver" in *"$arg"*) return 0 ;; esac
  base="$(basename "$dir")"
  case "$base" in *"$arg"*) return 0 ;; esac
  if [ -d "$arg" ] && [ "$(readlink -f "$arg")" = "$(readlink -f "$dir")" ]; then return 0; fi
  return 1
}

stop_one() {  # <端口> <pid> <版本> <检出> <kind> <id> <unit> <超时> → 0 成功 / 1 未确认
  local p="$1" pid="$2" ver="$3" dir="$4" kind="$5" id="$6" unit="$7" tmo="$8"
  local ppid waited=0 pcmd pcwd
  if ! is_dsh_web_pid "$pid"; then
    warn "端口 $p：PID $pid 不是 dsh web（cwd=$(proc_cwd "$pid")；cmd=$(proc_cmdline "$pid")）→ 拒绝动它"
    return 1
  fi
  ppid="$(proc_ppid "$pid")"
  if [ -n "$unit" ] && command -v systemctl >/dev/null 2>&1 && systemctl --user is-active --quiet "$unit" 2>/dev/null; then
    log "端口 $p：systemctl --user stop $unit（整 cgroup 优雅停机）"
    timeout "$tmo" systemctl --user stop "$unit" >/dev/null 2>&1 \
      || warn "systemctl stop $unit 超时或返回非零（继续等端口释放）"
  else
    log "端口 $p：向 PID $pid 发 SIGTERM（未托管实例，优雅停机）"
    kill -TERM "$pid" 2>/dev/null || warn "kill -TERM $pid 失败（可能已退出）"
  fi
  while port_listening "$p"; do
    if [ "$waited" -ge "$tmo" ]; then
      warn "等了 ${tmo}s 端口 $p 仍被占用 → 未强杀。请手工检查：ss -ltnp 'sport = :$p'"
      return 1
    fi
    sleep 1; waited=$((waited+1))
  done
  log "端口 $p 已释放（等了 ${waited}s）"
  # pnpm 包装进程可能残留（子进程退出后通常会自己走）；只在归属匹配时补一刀
  if [ -n "$ppid" ] && [ -d "/proc/$ppid" ]; then
    sleep 1
    if [ -d "/proc/$ppid" ]; then
      pcmd="$(proc_cmdline "$ppid")"; pcwd="$(proc_cwd "$ppid")"
      case "$pcmd$pcwd" in
        *"pnpm dsh web"*) log "包装进程 PID $ppid（pnpm）仍在，补发 SIGTERM"; kill -TERM "$ppid" 2>/dev/null || true ;;
        *) : ;;
      esac
    fi
  fi
  return 0
}

detach_stop() {  # <日志> <超时> <延迟> <原始参数...>：把自己投递到一次性 systemd 单元，stdout 输出单元名
  local logf="$1" tmo="$2" delay="$3"; shift 3
  command -v systemd-run >/dev/null 2>&1 \
    || die '没有 systemd-run，无法脱离 dsh 进程树安全执行自杀式停止。请在 dsh 外的终端里运行本命令。'
  mkdir -p "$(dirname "$logf")"; ( umask 077; : > "$logf" )
  local unitname="rdsh-stop-$(date +%Y%m%d-%H%M%S)"
  local args=(--user --unit="$unitname" --collect
              --setenv=PATH="$PATH" --setenv=HOME="$HOME"
              --setenv=DSH_STOP_DETACHED=1 --setenv=DSH_STOP_LOG="$logf")
  # systemd 不继承自定义环境变量（实测）：显式转发 RDSH_*/DSH_* 覆盖项
  local v
  for v in RDSH_BASE RDSH_CONFIG RDSH_MANAGE_ROOT RDSH_DATA_ROOT RDSH_BACKUP_ROOT \
           RDSH_SHARED_HOME RDSH_RUN_DIR DSH_LOG_DIR DSH_WEB_PORT DSH_WEB_LOG; do
    [ -n "${!v:-}" ] && args+=(--setenv="$v=${!v}")
  done
  systemd-run "${args[@]}" "$SELF" stop "$@" --timeout "$tmo" --delay "$delay" --force >/dev/null 2>&1 \
    || die '投递到 systemd 失败（systemd-run --user 不可用？）'
  printf '%s' "$unitname"
}

# ---- 作者资产：稳定根 + 软链 -------------------------------------------------
# 作者资产 = 与 DSH 版本无关、由用户或 agent 读写的东西；复制会在多版本间分叉。
# 注意 settings.yaml 不在此列：它随版本 schema 变，仍各留本 home。
AUTHOR_ASSETS=(skills lessons.md AGENTS.md .agent-presets facts.md backlog.md)

