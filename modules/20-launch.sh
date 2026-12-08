#!/bin/bash
# =============================================================================
# rdsh 模组：launch — 数据 home 播种、依赖自检、启动与后台投递
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=launch
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=数据 home 播种、依赖自检、启动与后台投递
# rdsh-module: end

seed_shared_root() {  # 一次性播种：把 <home> 里的真文件搬进稳定根（只搬稳定根缺的）
  local donor="$1" n
  for n in "${AUTHOR_ASSETS[@]}"; do
    [ -e "$SHARED_ROOT/$n" ] && continue
    [ -e "$donor/$n" ] || continue
    mv "$donor/$n" "$SHARED_ROOT/$n"
    log "  稳定根 <- $donor/$n"
  done
}

# <数据目录>：缺则建链；home 里有真文件则迁入稳定根后建链；两边都有只警告不动（原则 P1）
link_author_assets() {
  local data="$1" n
  for n in "${AUTHOR_ASSETS[@]}"; do
    if [ -L "$data/$n" ]; then
      continue                                   # 已是软链 → 幂等
    elif [ -e "$data/$n" ]; then
      if [ -e "$SHARED_ROOT/$n" ]; then
        warn "$n：home 与稳定根各有一份，未动（请人工决定保留哪份）"
        continue
      fi
      mv "$data/$n" "$SHARED_ROOT/$n"
      ln -s "$SHARED_ROOT/$n" "$data/$n"
      log "  $n：已迁入稳定根并建链"
    elif [ -e "$SHARED_ROOT/$n" ]; then
      ln -s "$SHARED_ROOT/$n" "$data/$n"
      log "  $n：建链"
    fi
  done
}

ensure_data_home() {
  local data="$1"
  # 调试环境：只建目录，**不播种、不建链** —— "默认全新"就落在这一支上。
  # 想加作者资产/凭据走 `rdsh debug add <id> --assets|--creds`（显式、可撤销）。
  if [ "$DEBUG_MODE" = "1" ]; then
    [ -d "$data" ] || { log "创建调试数据目录: $data"; mkdir -p "$data"; chmod 700 "$data"; }
    export DSH_HOME="$data"
    log "DSH_HOME=$DSH_HOME（调试环境：不播种、不建链）"
    return 0
  fi
  if [ "$data" = "$LEGACY_HOME" ]; then
    [ -d "$data" ] || die "数据目录 $data 不存在——疑似 ~/.dsh 已被移动。请先把它迁回，或改 .map 中对应行。"
    return
  fi
  if [ ! -d "$data" ]; then
    log "创建数据目录: $data"
    mkdir -p "$data"; chmod 700 "$data"
  fi
  mkdir -p "$SHARED_ROOT"
  # 首次使用：稳定根为空时，从旧数据根或本 home 的真文件播种（之后各版本只建链，不复制）
  if [ -z "$(ls -A "$SHARED_ROOT" 2>/dev/null)" ]; then
    [ -d "$LEGACY_HOME" ] && seed_shared_root "$LEGACY_HOME"
    seed_shared_root "$data"
  fi
  # settings.yaml 随版本 schema 变，仍从旧数据根复制进本 home（仅在 home 为空时）
  if [ -z "$(ls -A "$data" 2>/dev/null)" ] && [ -f "$LEGACY_HOME/settings.yaml" ]; then
    cp "$LEGACY_HOME/settings.yaml" "$data/"; log '  + settings.yaml（版本相关，留本 home）'
  fi
  link_author_assets "$data"
  export DSH_HOME="$data"
  log "DSH_HOME=$DSH_HOME"
  log "作者资产根: $SHARED_ROOT（skills/lessons.md/AGENTS.md/.agent-presets 均为软链）"
}

ensure_built() {
  local dir="$1"
  if [ -d "$dir/node_modules" ] && [ -f "$dir/.installed" ]; then
    log '检出已就绪(node_modules + .installed)，跳过安装'
    # 自愈：检出就绪但账本里没有它 → 补登记（只写事实，不改角色）
    state_sync_checkout "$dir" || true
    return
  fi
  if [ "$AUTO_INSTALL" != "1" ]; then
    warn "检出缺依赖：请先运行 rdsh install $(basename "$dir")"
    return
  fi
  log "检出缺依赖，自动安装: $dir"
  cd "$dir" || die "无法进入 $dir"
  if ! git rev-parse --git-dir >/dev/null 2>&1; then
    git init >/dev/null; git add . >/dev/null; git commit -qm "Auto-init for build" || true
  fi
  command -v pnpm >/dev/null || die '未找到 pnpm'
  log 'pnpm install ...（依赖较大，请耐心等待）'
  pnpm install || die 'pnpm install 失败'
  log 'pnpm run build ...（较慢，请耐心等待）'
  pnpm run build || die 'pnpm run build 失败'
  state_record_install "$dir"
  log '安装完成(.installed + 状态账本已登记)'
}

launch_entry() {
  local entry="$1" dry="$2" port="${3:-$WEB_PORT}" ver dir data
  ver=$(entry_field "$entry" 1); dir=$(entry_field "$entry" 2)
  data="${ENTRY_HOME_OVERRIDE:-$(entry_field "$entry" 4)}"
  log "启动版本: $ver"
  log "检出目录: $dir"
  log "监听端口: $port"
  if [ "$dry" = "1" ]; then echo "DSH_HOME  : $data"; return 0; fi
  if port_busy "$port"; then
    die "127.0.0.1:$port 已被占用：$(port_owner_desc "$port")。请先停掉旧实例，或用 --port 换端口。"
  fi
  ensure_data_home "$data"
  ensure_built "$dir"
  cd "$dir" || die "无法进入 $dir"
  command -v pnpm >/dev/null || die '未找到 pnpm'
  # 启动输出同时落盘：事后可检索插件/技能监听器的报错（此前这类报错只在终端里，无法复查）
  local logfile="$LOG_DIR/web-$ver-$port.log"
  if [ "$WEB_LOG" = "1" ]; then
    mkdir -p "$LOG_DIR"; chmod 700 "$LOG_DIR" 2>/dev/null || true
    ( umask 077; [ -f "$logfile" ] || : > "$logfile" )   # 文件权限 600（含访问 token）
    log "启动日志: $logfile（含访问 token，勿外传；rdsh run --no-log 可关）"
    exec > >(tee -a "$logfile") 2>&1
  fi
  # 登记注解：PID 未知（马上就 exec 了），ss 会补上；这里主要记单元名与日志路径，
  # 让 status/stop 知道"这个实例是被 systemd 托管的"（停它可以整 cgroup 优雅收掉）。
  registry_put "$port" "" "$ver" "$dir" "$data" "$INSTANCE_KIND" "$INSTANCE_ID" "$(cgroup_unit)" "$logfile"
  log '启动 dsh web（Ctrl+C 退出）...'
  local webflags=(--port "$port")
  [ "$NO_OPEN" = "1" ] && webflags+=(--no-open)
  exec pnpm dsh web "${webflags[@]}"
}

# 纳入管理询问（模式）：1=全面隔离 2=仅数据隔离 3=本体移动数据不动；默认 1
adopt_prompt() {
  local path="$1" ver mode=""
  ver=$(read_version "$path")
  printf '\n检测到新检出（未纳入管理）：\n' >&2
  printf '  路径 : %s\n  版本 : %s\n' "$path" "$ver" >&2
  printf '  数据目录将隔离到 %s/%s\n\n' "$DATA_ROOT" "$ver" >&2
  printf '请选择隔离方式：\n' >&2
  printf '  1) 全面隔离(推荐)：项目移入 %s，数据隔离到 %s/%s\n' "$MANAGE_ROOT" "$DATA_ROOT" "$ver" >&2
  printf '  2) 仅数据隔离    ：项目本体不动，只把数据隔离\n' >&2
  printf '  3) 本体移动，数据不动：项目移入 %s，数据继续用旧位置\n' "$MANAGE_ROOT" >&2
  printf '  回车=1，q=取消> ' >&2
  local sel=""
  read -r sel || true
  sel=$(clean_input "$sel")
  case "$sel" in
    ""|1) mode=iso ;;
    2) mode=link ;;
    3) mode=body ;;
    q|Q) die '已取消' ;;
    *) warn "无效输入“$sel”，默认全面隔离" >&2; mode=iso ;;
  esac
  printf '%s' "$mode"
}

# 把一个未管理检出纳入管理；输出最终条目（stdout 纯净；日志走 stderr）
adopt_and_entry() {
  local path="$1" mode="$2" ver base dest entry data key other
  ver=$(read_version "$path"); base=$(basename "$path"); dest="$MANAGE_ROOT/$base"
  # B7 扫重：同版本的又一份 → 分配次号（max+1，含墓碑，绝不重用），数据 home 用 <键>
  path="$(readlink -f "$path")"
  key="$(key_for_dir "$path" "$ver")"
  other="$(state_kv_get "$key" dir)"
  if [ -n "$other" ] && [ "$other" != "$path" ]; then
    key="$(state_next_key "$ver")"
    log "同版本第二份检出：分配次号 $key（数据 home $DATA_ROOT/$key，两份各自独立启动）" >&2
  fi
  case "$mode" in
    iso )
      [ -e "$dest" ] && die "目标 $dest 已存在，请手动处理"
      log "移入管理目录: $path -> $dest" >&2
      mv "$path" "$dest"
      data="$DATA_ROOT/$key"
      ENTRIES+=("$ver|$dest|$base|$data")
      printf '%s\n' "${ENTRIES[-1]}"
      ;;
    link )
      data="$DATA_ROOT/$key"
      add_map_line "ext|$path|$data"
      log "登记外部检出(本体不动): $path (键 $key，数据 $data)" >&2
      ENTRIES+=("$ver|$path|$base|$data")
      printf '%s\n' "${ENTRIES[-1]}"
      ;;
    body )
      [ -e "$dest" ] && die "目标 $dest 已存在，请手动处理"
      log "移入管理目录: $path -> $dest（数据留在旧位置 $LEGACY_HOME）" >&2
      mv "$path" "$dest"
      add_map_line "dir|$base|$LEGACY_HOME"
      data="$LEGACY_HOME"
      ENTRIES+=("$ver|$dest|$base|$data")
      printf '%s\n' "${ENTRIES[-1]}"
      ;;
  esac
}

# ---- 启动：端口规划 / 同 home 守卫 / 后台批量 ----
next_port() {  # 默认加一：在跑实例的最大端口 +1；一个都没有则从 $WEB_PORT 起找空闲
  local max="" p pid
  for p in $(listening_ports); do
    pid="$(port_pid "$p")"
    [ -n "$pid" ] || continue
    is_dsh_web_pid "$pid" || continue
    if [ -z "$max" ] || [ "$p" -gt "$max" ]; then max="$p"; fi
  done
  if [ -n "$max" ]; then port_free_from $((max + 1)); else port_free_from "$WEB_PORT"; fi
}

home_conflict_port() {  # <DSH_HOME> → 已有实例用着它的端口（无则空）
  local want="$1" rows p pid _a data _b _c _d _e
  [ -n "$want" ] || return 0
  want="$(readlink -f "$want" 2>/dev/null || printf '%s' "$want")"
  rows="$(instances_live)"
  while IFS='|' read -r p pid _a _b data _c _d _e _f; do
    [ -n "$p" ] || continue
    [ -n "$data" ] || data="$LEGACY_HOME"
    if [ "$(readlink -f "$data" 2>/dev/null || printf '%s' "$data")" = "$want" ]; then
      printf '%s' "$p"; return 0
    fi
  done <<< "$rows"
  return 0
}

resolve_or_adopt() {  # <目标串> <端口> → 条目（UNMANAGED 时走登记流程；stdout 只输出条目）
  local target="$1" want_port="$2" entry mode owner upath
  entry="$(resolve_target "$target")"
  if [[ "$entry" == UNMANAGED:* ]]; then
    upath="${entry#UNMANAGED:}"
    owner="$(port_owner_cwd "$want_port")"
    if [ -n "$owner" ] && [ "$(readlink -f "$owner")" = "$upath" ]; then
      die "该检出正在运行中，不能移动/重新登记。请先停掉它。"
    fi
    if has_tty; then
      mode="$(adopt_prompt "$upath")"
    else
      log "非交互环境：按“仅数据隔离”登记 $upath"
      mode=link
    fi
    entry="$(adopt_and_entry "$upath" "$mode")"
  fi
  printf '%s\n' "$entry"
}

launch_bg_one() {  # <条目> <端口> <等待秒数> <noopen 0/1> → 0 就绪 / 1 真的没成 / 3 已投递但未确认就绪
  local entry="$1" p="$2" tmo="$3" noopen="$4"
  local ver dir data unit unitname logf pid waited ts
  ver=$(entry_field "$entry" 1); dir=$(entry_field "$entry" 2)
  data="${ENTRY_HOME_OVERRIDE:-$(entry_field "$entry" 4)}"
  unit="dsh-web-$ver-$p"
  [ "$INSTANCE_KIND" = "debug" ] && unit="rdsh-dbg-$INSTANCE_ID-$p"
  logf="$LOG_DIR/web-$ver-$p.log"
  mkdir -p "$LOG_DIR"; chmod 700 "$LOG_DIR" 2>/dev/null || true
  local common=(--collect --setenv=PATH="$PATH" --setenv=HOME="$HOME" --setenv=DSH_LAUNCH_DETACHED=1)
  local v
  for v in RDSH_BASE RDSH_CONFIG RDSH_MANAGE_ROOT RDSH_DATA_ROOT RDSH_BACKUP_ROOT \
           RDSH_SHARED_HOME RDSH_RUN_DIR DSH_LOG_DIR DSH_WEB_PORT DSH_WEB_LOG; do
    [ -n "${!v:-}" ] && common+=(--setenv="$v=${!v}")
  done
  local cmd=("$SELF" start "$dir" --port "$p" --foreground)
  [ "$INSTANCE_KIND" = "debug" ] && cmd+=(--debug "$INSTANCE_ID")
  [ "$noopen" = "1" ] && cmd+=(--no-open)
  [ "$WEB_LOG" = "1" ] || cmd+=(--no-log)
  if ! systemd-run --user --unit="$unit" "${common[@]}" "${cmd[@]}" >/dev/null 2>&1; then
    ts="$(date +%s)"; unitname="$unit-$ts"
    warn "单元名 $unit 已被占用，改用 $unitname"
    systemd-run --user --unit="$unitname" "${common[@]}" "${cmd[@]}" >/dev/null 2>&1 \
      || { warn "投递到 systemd 失败（systemd-run --user 不可用？）"; return 1; }
    unit="$unitname"
  fi
  log "已投递 unit=$unit，等端口 $p 就绪…"
  waited=0
  while ! port_listening "$p"; do
    if [ "$waited" -ge "$tmo" ]; then
      warn "端口 $p 在 ${tmo}s 内**没等到就绪** —— unit 仍在后台继续（首次安装可能很慢）"
      warn "  → 确认最终成功：rdsh status   /   ss -ltnp | grep :$p"
      warn "  → 诊断：systemctl --user status $unit    日志：$logf"
      # 2026-10-12：改专用码 3。原来和"真的没成"共用 1，调用方无法分辨
      # 「没确认就绪」与「启动失败」——正是家规必背/F-52 要防的那种混淆。
      return 3
    fi
    sleep 1; waited=$((waited+1))
  done
  pid="$(port_pid "$p")"
  if ! is_dsh_web_pid "$pid"; then
    warn "端口 $p 上的进程不是我们的 dsh web（PID ${pid:-?}）—— 可能被别的服务占了。未登记。"
    return 1
  fi
  registry_put "$p" "$pid" "$ver" "$dir" "$data" "$INSTANCE_KIND" "$INSTANCE_ID" "$unit" "$logf"
  if [ "$INSTANCE_KIND" = "debug" ]; then
    log "已启动调试环境：$INSTANCE_ID（$ver）  端口 $p  PID $pid  等了 ${waited}s"
  else
    log "已启动：$ver  端口 $p  PID $pid  等了 ${waited}s"
  fi
  printf '        URL: http://127.0.0.1:%s/    日志: %s\n' "$p" "$logf"
  return 0
}

# ---- 调试环境：可丢弃沙箱 ----------------------------------------------------
# 布局：$DEBUG_ROOT/<id>.env（清单 600）+ $DEBUG_ROOT/<id>/（就是 DSH_HOME，默认**完全空**）。
# 「默认全新」= 不播种 settings、不链作者资产、不链凭据；要什么用 `debug add` 显式加，可 `detach` 摘掉。
# id 规则（硬约束）：必须以字母开头 —— 保证 `rdsh run 0.1.7` 永远命中正式版本，不会撞上沙箱名。
