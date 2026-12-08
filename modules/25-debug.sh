#!/bin/bash
# =============================================================================
# rdsh 模组：debug — 可丢弃调试沙箱
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=debug
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=可丢弃调试沙箱
# rdsh-module: command=debug:cmd_debug
# rdsh-module: end

debug_env_file() { printf '%s/%s.env' "$DEBUG_ROOT" "$1"; }
debug_home()     { printf '%s/%s' "$DEBUG_ROOT" "$1"; }
debug_ids() {
  [ -d "$DEBUG_ROOT" ] || return 0
  local f
  for f in "$DEBUG_ROOT"/*.env; do
    [ -f "$f" ] || continue
    basename "$f" .env
  done
}
debug_get() {  # <id> <键> → 值（无则空）
  local f; f="$(debug_env_file "$1")"
  [ -f "$f" ] || return 0
  sed -nE "s/^$2=(.*)$/\1/p" "$f" | tail -1
}
debug_put() {  # <id> <版本> <检出> <assets 0/1> <creds none|link|copy>
  local id="$1" f created
  f="$(debug_env_file "$id")"; created="$(debug_get "$id" created)"
  [ -n "$created" ] || created="$(date -Is)"
  mkdir -p "$DEBUG_ROOT"; chmod 700 "$DEBUG_ROOT" 2>/dev/null || true
  ( umask 077
    { printf 'id=%s\n'      "$id"
      printf 'ver=%s\n'     "$2"
      printf 'dir=%s\n'     "$3"
      printf 'home=%s\n'    "$(debug_home "$id")"
      printf 'created=%s\n' "$created"
      printf 'assets=%s\n'  "$4"
      printf 'creds=%s\n'   "$5"
    } > "$f" )
}
debug_load() {  # <id> → 0/1；设好 DEBUG_MODE/ENTRY_HOME_OVERRIDE/INSTANCE_KIND/INSTANCE_ID
  local id="$1" home
  [ -n "$(debug_get "$id" home)" ] || return 1
  home="$(debug_home "$id")"
  [ -d "$home" ] || return 1
  DEBUG_MODE=1; ENTRY_HOME_OVERRIDE="$home"; INSTANCE_KIND=debug; INSTANCE_ID="$id"
  return 0
}
debug_port_of() {  # <id> → 该环境正在跑的端口（无则空）
  local p _pid _ver _dir _data _kind _id _unit _st
  while IFS='|' read -r p _pid _ver _dir _data _kind _id _unit _st; do
    [ -n "$p" ] || continue
    [ "$_id" = "$1" ] && { printf '%s' "$p"; return 0; }
  done <<< "$(instances_live)"
  return 0
}
debug_link_assets() {  # <home>：只建软链；home 里已有真文件只警告不动（P1）
  local home="$1" n
  for n in "${AUTHOR_ASSETS[@]}"; do
    [ -e "$SHARED_ROOT/$n" ] || { warn "稳定根没有 $n，跳过"; continue; }
    [ -L "$home/$n" ] && continue
    if [ -e "$home/$n" ]; then warn "$home/$n 已是真文件，未动"; continue; fi
    ln -s "$SHARED_ROOT/$n" "$home/$n"
    log "  + $n → $SHARED_ROOT/$n"
  done
}
debug_unlink_assets() {  # <home>：只摘"指向稳定根"的软链（把链接本身挪进回收目录，真身不动）
  local home="$1" n
  for n in "${AUTHOR_ASSETS[@]}"; do
    if [ -L "$home/$n" ] && [ "$(readlink -f "$home/$n")" = "$(readlink -f "$SHARED_ROOT/$n")" ]; then
      rdsh_trash_quiet "$home/$n"; log "  - $n"
    fi
  done
}
creds_source() {  # 凭据源：优先各版本 home，其次 ~/.dsh
  local e data
  for e in "${ENTRIES[@]}"; do
    data="$(entry_field "$e" 4)"
    [ -f "$data/.credentials.yaml" ] && { printf '%s' "$data/.credentials.yaml"; return 0; }
  done
  [ -f "$LEGACY_HOME/.credentials.yaml" ] && printf '%s' "$LEGACY_HOME/.credentials.yaml"
  return 0
}
debug_link_creds() {  # <home> [link|copy]
  local home="$1" mode="${2:-link}" src
  src="$(creds_source)"
  [ -n "$src" ] || { warn '找不到 .credentials.yaml（各版本 home 与 ~/.dsh 都没有）→ 跳过凭据'; return 1; }
  if [ -L "$home/.credentials.yaml" ]; then
    if [ "$(readlink -f "$home/.credentials.yaml")" = "$(readlink -f "$src")" ]; then
      log '  = .credentials.yaml 已链到同一份源，跳过'
      return 0
    fi
    rdsh_trash "$home/.credentials.yaml"      # 别的软链：挪走留痕再链
  elif [ -e "$home/.credentials.yaml" ]; then
    # dsh 首启会自己建一个空的 .credentials.yaml（不带 key）；要接真凭据就得先把它挪走
    rdsh_trash "$home/.credentials.yaml"
  fi
  if [ "$mode" = "copy" ]; then
    cp -p "$src" "$home/.credentials.yaml"
    chmod 600 "$home/.credentials.yaml"    # dsh 硬校验：凭据文件不能有组/其他位
    log '  + .credentials.yaml（独立复制一份，已 chmod 600）'
  else
    ln -s "$src" "$home/.credentials.yaml"
    log "  + .credentials.yaml → $src（软链，读写同一份）"
  fi
}
debug_unlink_creds() {  # <home>
  local home="$1"
  [ -L "$home/.credentials.yaml" ] || return 0
  rdsh_trash_quiet "$home/.credentials.yaml"; log '  - .credentials.yaml（链接挪走，真身未动）'
}

cmd_debug_ls() {
  local ids; ids="$(debug_ids)"
  if [ -z "$ids" ]; then
    log "还没有调试环境。新建：rdsh debug new <版本> --tag __NAME__ [--assets] [--creds] [--start]"
    return 0
  fi
  local id home ver created assets creds size port rows; rows="$(instances_live)"
  printf '\n调试环境（%s）：\n' "$DEBUG_ROOT"
  for id in $ids; do
    home="$(debug_home "$id")"; ver="$(debug_get "$id" ver)"; created="$(debug_get "$id" created)"
    assets="$(debug_get "$id" assets)"; creds="$(debug_get "$id" creds)"
    size="$(du -sh "$home" 2>/dev/null | cut -f1 || true)"
    port="$(debug_port_of "$id")"
    printf '  %-14s %-14s %s\n' "$id" "$ver" "$([ -n "$port" ] && echo "运行中（端口 $port）" || echo '未运行')"
    printf '        home: %s (%s)   创建: %s\n' "$home" "${size:-?}" "$created"
    printf '        作者资产: %s   凭据: %s\n' \
      "$([ "$assets" = "1" ] && echo '已链' || echo '无')" \
      "$([ -z "$creds" ] || [ "$creds" = "none" ] && echo '无' || echo "$creds")"
    printf '        启动: rdsh debug start %s     删除: rdsh debug rm %s\n' "$id" "$id"
  done
}

cmd_debug_new() {
  local ver="" tag="" assets=0 creds="none" port="" start=0 dry=0 a
  local -a sargs=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --tag ) shift; [ $# -gt 0 ] || die '--tag 需要名字'; tag="$1" ;;
      --tag=* ) tag="${a#--tag=}" ;;
      --assets ) assets=1 ;;
      --creds ) creds=link ;;
      --copy-creds ) creds=copy ;;
      --port ) shift; [ $# -gt 0 ] || die '--port 需要端口号'; sargs+=(--port "$1") ;;
      --port=* ) sargs+=(--port "${a#--port=}") ;;
      --no-open|--open|--foreground|--fg ) sargs+=("$a") ;;
      --start ) start=1 ;;
      --dry-run|-n ) dry=1 ;;
      -*) die "未知选项：$a（用 rdsh help 看用法）" ;;
      * ) ver="$a" ;;
    esac
    shift
  done
  [ -n "$ver" ] || die '用法: rdsh debug new <版本|序号|项目名|路径> [--tag 名] [--assets] [--creds|--copy-creds] [--port N] [--start] [--dry-run]'
  local entry; entry="$(resolve_target "$ver")"
  [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理，先 rdsh add <路径> --mode iso|link|body'
  local rver id home i
  rver="$(entry_field "$entry" 1)"
  if [ -z "$tag" ]; then
    i=1; while [ -e "$(debug_env_file "d$i")" ] || [ -d "$(debug_home "d$i")" ]; do i=$((i+1)); done
    id="d$i"
  else
    id="$tag"
  fi
  case "$id" in
    [A-Za-z]*) ;;
    *) die "调试环境 id 必须以字母开头（收到：$id）—— 这样 rdsh run <版本> 永远不会撞上沙箱名" ;;
  esac
  case "$id" in *[!A-Za-z0-9._-]*) die "id 只能含字母数字与 . _ -（收到：$id）" ;; esac
  home="$(debug_home "$id")"
  if [ -e "$(debug_env_file "$id")" ] || [ -d "$home" ]; then
    die "调试环境 “$id” 已存在（rdsh debug ls 看）"
  fi
  log "新建调试环境: $id（版本 $rver）"
  printf '  DSH_HOME : %s\n  检出     : %s\n  正式数据 : %s（本命令不会碰它）\n' \
    "$home" "$(entry_field "$entry" 2)" "$(entry_field "$entry" 4)"
  if [ "$dry" = "1" ]; then log '--dry-run：未创建任何东西。'; return 0; fi
  mkdir -p "$home"; chmod 700 "$home"
  debug_put "$id" "$rver" "$(entry_field "$entry" 2)" "$assets" "$creds"
  log '默认全新：不播种 settings、不链作者资产、不链凭据'
  if [ "$assets" = "1" ]; then debug_link_assets "$home"; fi
  if [ "$creds" != "none" ]; then debug_link_creds "$home" "$creds" || true; fi
  log "创建完成。启动：rdsh debug start $id    删除：rdsh debug rm $id"
  if [ "$start" = "1" ]; then
    cmd_debug_start "$id" "${sargs[@]}"
  fi
}

cmd_debug_start() {
  local id="${1:-}"; [ -n "$id" ] || die '用法: rdsh debug start <id> [--port N] [--foreground] [--no-open]'
  shift
  debug_load "$id" || die "没有调试环境 “$id”（rdsh debug ls 看）"
  local dir; dir="$(debug_get "$id" dir)"
  [ -d "$dir" ] || die "调试环境 $id 的检出已不存在：$dir"
  cmd_start "$dir" --debug "$id" "$@"
}

cmd_debug_stop() {
  local id="${1:-}"; [ -n "$id" ] || die '用法: rdsh debug stop <id>'
  debug_load "$id" >/dev/null 2>&1 || die "没有调试环境 “$id”"
  shift
  cmd_stop "$id" "$@"
}

cmd_debug_add() {  # <id> [--assets] [--creds|--copy-creds]
  local id="${1:-}"; [ -n "$id" ] || die '用法: rdsh debug add <id> [--assets] [--creds|--copy-creds]'
  shift
  [ -f "$(debug_env_file "$id")" ] || die "没有调试环境 “$id”"
  local home a assets creds did=0
  home="$(debug_home "$id")"
  assets="$(debug_get "$id" assets)"; [ -n "$assets" ] || assets=0
  creds="$(debug_get "$id" creds)";   [ -n "$creds" ]  || creds=none
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --assets ) debug_link_assets "$home"; assets=1; did=1 ;;
      --creds ) if debug_link_creds "$home" link; then creds=link; fi; did=1 ;;
      --copy-creds ) if debug_link_creds "$home" copy; then creds=copy; fi; did=1 ;;
      *) die "未知选项：$a（--assets / --creds / --copy-creds）" ;;
    esac
    shift
  done
  [ "$did" = "1" ] || die '要加什么？--assets / --creds / --copy-creds'
  debug_put "$id" "$(debug_get "$id" ver)" "$(debug_get "$id" dir)" "$assets" "$creds"
  log '清单已更新'
  warn 'skills 与 .credentials.yaml 是热重载的（应即时生效）；AGENTS.md / .agent-presets 通常要重启实例'
  log "生效：rdsh debug stop $id && rdsh debug start $id"
}

cmd_debug_detach() {  # <id> [--assets] [--creds]（不带参数 = 全摘）
  local id="${1:-}"; [ -n "$id" ] || die '用法: rdsh debug detach <id> [--assets] [--creds]'
  shift
  [ -f "$(debug_env_file "$id")" ] || die "没有调试环境 “$id”"
  local home assets creds a all=1
  home="$(debug_home "$id")"
  assets="$(debug_get "$id" assets)"; [ -n "$assets" ] || assets=0
  creds="$(debug_get "$id" creds)";   [ -n "$creds" ]  || creds=none
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --assets ) debug_unlink_assets "$home"; assets=0; all=0 ;;
      --creds ) debug_unlink_creds "$home"; creds=none; all=0 ;;
      *) die "未知选项：$a（--assets / --creds）" ;;
    esac
    shift
  done
  if [ "$all" = "1" ]; then
    debug_unlink_assets "$home"; debug_unlink_creds "$home"; assets=0; creds=none
  fi
  debug_put "$id" "$(debug_get "$id" ver)" "$(debug_get "$id" dir)" "$assets" "$creds"
  warn '真身（稳定根里的资产 / 源凭据）未动；被摘掉的软链在回收目录，mv 回去即可还原'
}

cmd_debug_rm() {  # <id> | --all | --older-than 7d
  local dry=0 all=0 older="" id="" a
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --dry-run|-n ) dry=1 ;;
      --all ) all=1 ;;
      --older-than ) shift; older="${1:-}"; [ -n "$older" ] || die '--older-than 需要天数，如 7d' ;;
      -*) die "未知选项：$a" ;;
      * ) id="$a" ;;
    esac
    shift
  done
  local ids="" x c cut days
  if [ "$all" = "1" ]; then
    ids="$(debug_ids)"
  elif [ -n "$older" ]; then
    days="${older%d}"; case "$days" in ''|*[!0-9]*) die "--older-than 形如 7d（收到：$older）" ;; esac
    cut=$(( $(date +%s) - days * 86400 ))
    for x in $(debug_ids); do
      c="$(debug_get "$x" created)"; c="$(date -d "$c" +%s 2>/dev/null || echo 0)"
      [ "$c" -lt "$cut" ] && ids="$ids $x"
    done
  else
    [ -n "$id" ] || die '用法: rdsh debug rm <id> | --all | --older-than 7d（可加 --dry-run）'
    ids="$id"
  fi
  ids="$(printf '%s' "$ids" | tr ' ' '\n' | sed '/^$/d' | tr '\n' ' ')"
  if [ -z "${ids// /}" ]; then log '没有匹配的调试环境'; return 0; fi
  # 硬白名单：只能是 $DEBUG_ROOT 下的、且带清单的环境（正式 data/<版本> 到不了这里）
  for x in $ids; do
    [ -f "$(debug_env_file "$x")" ] || die "“$x” 不是调试环境（没有清单）—— 拒绝删除"
    case "$(debug_home "$x")" in "$DEBUG_ROOT"/*) ;; *) die "路径不在 $DEBUG_ROOT 下：$(debug_home "$x")" ;; esac
  done
  warn "将处理：$ids"
  local p
  for x in $ids; do
    p="$(debug_port_of "$x")"
    if [ -n "$p" ]; then
      if [ "$dry" = "1" ]; then
        log "[dry-run] 会先停端口 $p（环境 $x）"
      else
        cmd_stop "$x" || { warn "环境 $x 的实例未确认停止 → 跳过删除"; continue; }
      fi
    fi
  done
  if [ "$dry" = "1" ]; then log '--dry-run：未删除任何东西。'; return 0; fi
  # 整个环境（home + 清单文件）作为**一个**回收条目挪走：清单里带逐项还原命令
  local -a srcs=()
  for x in $ids; do
    [ -e "$(debug_home "$x")" ] && srcs+=("$(debug_home "$x")")
    [ -e "$(debug_env_file "$x")" ] && srcs+=("$(debug_env_file "$x")")
  done
  if [ "${#srcs[@]}" -gt 0 ]; then
    trash_mv --label "debug-${ids// /+}" --reason "调试环境删除：$ids" "${srcs[@]}" || warn '回收条目创建失败'
    log "已挪走：$ids"
  else
    warn '没有需要挪走的东西'
  fi
  log "还原：rdsh trash ls 看条目 → rdsh trash restore <条目>（或直接照 .rdsh-trash.kv 里的 restore.N 行）"
}

cmd_debug_env() {  # <id>：打印可直接 eval 的环境
  local id="${1:-}"; [ -n "$id" ] || die '用法: rdsh debug env <id>'
  debug_load "$id" >/dev/null 2>&1 || die "没有调试环境 “$id”"
  printf 'export DSH_HOME=%s\n' "$(debug_home "$id")"
  printf 'cd %s\n' "$(debug_get "$id" dir)"
}

cmd_debug() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    ""|ls|list ) cmd_debug_ls ;;
    new|create ) cmd_debug_new "$@" ;;
    start|up ) cmd_debug_start "$@" ;;
    stop|down ) cmd_debug_stop "$@" ;;
    add ) cmd_debug_add "$@" ;;
    detach ) cmd_debug_detach "$@" ;;
    rm|delete ) cmd_debug_rm "$@" ;;
    env ) cmd_debug_env "$@" ;;
    -h|--help|help ) printf 'rdsh debug new|start|stop|ls|add|detach|rm|env　（详见 rdsh help）\n' ;;
    * ) die "未知子命令：debug $sub（可用：new start stop ls add detach rm env）" ;;
  esac
}

