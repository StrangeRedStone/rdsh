#!/bin/bash
# =============================================================================
# rdsh 模组：lifecycle — 实例生命周期：启动/停止/列表/状态/安装/卸载/调试/exec/cd/add
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=lifecycle
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=实例生命周期：启动/停止/列表/状态/安装/卸载/调试/exec/cd/add
# rdsh-module: command=start|run:cmd_start
# rdsh-module: command=list|ls:cmd_list
# rdsh-module: command=status:cmd_status
# rdsh-module: command=stop|down:cmd_stop
# rdsh-module: command=exec:cmd_exec
# rdsh-module: command=cd:cmd_cd
# rdsh-module: command=add:cmd_add
# rdsh-module: command=install:cmd_install
# rdsh-module: command=uninstall:cmd_uninstall
# rdsh-module: end

cmd_exec() {  # exec [<目标>] -- <命令...>；省略目标 = current
  local target="" a; local -a args=()
  if [ "${1:-}" = "--" ]; then
    target="$(entry_field "$(pick_default)" 3)"; shift; args=("$@")
  else
    while [ $# -gt 0 ]; do
      a="$1"
      if [ "$a" = "--" ]; then shift; args=("$@"); break; fi
      target="$a"; shift
    done
  fi
  [ -n "$target" ] || die '用法: rdsh exec [目标] -- <命令...>（省略目标 = current）'
  [ "${#args[@]}" -gt 0 ] || die '用法: rdsh exec <目标> -- <命令...>（-- 后面是要跑的命令）'
  local dir home entry
  if [ -n "$(debug_get "$target" home)" ]; then
    debug_load "$target" >/dev/null 2>&1 || die "调试环境 $target 不可用"
    dir="$(debug_get "$target" dir)"; home="$(debug_home "$target")"
  else
    entry="$(resolve_target "$target")"
    [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理，先 rdsh add <路径> --mode iso|link|body'
    dir="$(entry_field "$entry" 2)"; home="$(entry_field "$entry" 4)"
  fi
  [ -d "$dir" ] || die "检出不存在：$dir"
  log "环境 $home（检出 $dir）"
  ( cd "$dir" && DSH_HOME="$home" exec "${args[@]}" )
}

cmd_cd() {  # cd [<目标>] [--print] [--manage] [--list|--json] [--enter] [--exec -- <命令...>]
  # 用户 2026-12-13：默认要“直接去那里”，不是打印路径。
  # 子进程改不了父 shell 的 cwd，所以默认进入目标目录的**子 shell**（exit 返回）；
  # 脚本要路径用 --print；--json 机器可读。
  local target="" list=0 json=0 enter=0 print=0 exec_mode=0 manage=0 a
  local -a args=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --list|-l ) list=1 ;;
      --json ) json=1 ;;
      --enter|-e ) enter=1 ;;
      --print|-p ) print=1 ;;
      --exec ) exec_mode=1 ;;
      --manage|-m ) manage=1 ;;
      -- ) shift; args=("$@"); break ;;
      -h|--help )
        printf '用法: rdsh cd [<目标>] [--print] [--manage] [--list|--json] [--enter] [--exec -- <命令…>]\n'
        printf '  默认进入目标目录的子 shell（等价于 cd 到那里；exit 返回）；\n'
        printf '  --print 只打印绝对路径（给 $(...) / 脚本用）；--list 列出全部；--json 机器可读；\n'
        printf '  --manage 指向 rdsh 部署目录；--exec 在该目录下执行命令。\n'
        return 0 ;;
      -* ) die "未知选项：$a（用 rdsh cd --help）" ;;
      * ) if [ -z "$target" ]; then target="$a"; else die "多余参数：$a"; fi ;;
    esac
    shift
  done
  [ "$enter" = 1 ] && [ "$exec_mode" = 1 ] && die '--enter 与 --exec 只能选一个'
  [ "$enter" = 1 ] && [ "$print" = 1 ] && die '--enter 与 --print 只能选一个'
  [ "$exec_mode" = 1 ] && [ "${#args[@]}" -eq 0 ] && die '--exec 需要 -- <命令…>（例如 rdsh cd --manage --exec -- bash migrate.sh a b）'
  # 未指定目标但明确要“进入/打印/执行”时，默认 current（用户 2026-12-13）
  if [ -z "$target" ] && [ "$list" = 0 ] && [ "$manage" = 0 ] && [ "$json" = 0 ] \
     && { [ "$print" = 1 ] || [ "$enter" = 1 ] || [ "$exec_mode" = 1 ]; }; then
    target="$(entry_field "$(pick_default)" 3)"   # 目录名，供 resolve_target 解析
  fi
  [ "$list" = 1 ] && [ -n "$target" ] && die '--list 不接受目标'
  [ "$manage" = 1 ] && [ -n "$target" ] && die '--manage 不接受目标'
  if [ "$json" = 1 ] && ! command -v jq >/dev/null 2>&1; then die '--json 需要 jq'; fi

  # rdsh 部署目录（migrate.sh 等脚本所在处；不是检出）
  if [ "$manage" = 1 ]; then
    local dir="$MANAGE_ROOT" home=""
    [ -d "$dir" ] || die "rdsh 部署目录不存在：$dir"
    if [ "$json" = 1 ]; then jq -cn --arg dir "$dir" '{kind:"manage",dir:$dir}'; return 0; fi
    if [ "$exec_mode" = 1 ]; then ( cd "$dir" && unset DSH_HOME; exec "${args[@]}" ); return 0; fi
    if [ "$print" = 1 ]; then printf '%s\n' "$dir"; return 0; fi
    log "进入子 shell：$dir（rdsh 部署目录；exit 返回）"
    ( cd "$dir" && unset DSH_HOME; exec "${SHELL:-bash}" -i ); return 0
  fi

  # 列表（无目标 / --list）
  if [ "$list" = 1 ] || [ -z "$target" ]; then
    if [ "$json" = 1 ]; then
      local first=1 e ver dir base data key role
      printf '['
      for e in "${ENTRIES[@]}"; do
        ver=$(entry_field "$e" 1); dir=$(entry_field "$e" 2); base=$(entry_field "$e" 3); data=$(entry_field "$e" 4)
        key=$(entry_key "$e"); role="$(state_role_of "$key")"
        [ "$first" = 1 ] || printf ','
        jq -cn --arg key "$key" --arg version "$ver" --arg role "$role" \
          --arg dir "$dir" --arg data "$data" --arg base "$base" \
          '{key:$key,version:$version,role:$role,dir:$dir,data:$data,base:$base}'
        first=0
      done
      printf ']\n'
    else
      local i=1 e ver dir base data key role
      printf '已管理检出（%d）：\n' "${#ENTRIES[@]}"
      for e in "${ENTRIES[@]}"; do
        ver=$(entry_field "$e" 1); dir=$(entry_field "$e" 2); base=$(entry_field "$e" 3); data=$(entry_field "$e" 4)
        key=$(entry_key "$e"); role="$(state_role_of "$key")"
        printf '  [%d] %-20s %-12s %-16s 检出: %s\n' "$i" "$key" "$(built_status "$dir")" "$role" "$dir"
        printf '       数据: %s\n' "$data"
        i=$((i+1))
      done
      printf '用 rdsh cd <序号|版本|目录名|路径> 进入该目录；--print 只打印路径；--exec 执行命令。\n'
    fi
    return 0
  fi

  local dir home entry
  if [ -n "$(debug_get "$target" home)" ]; then
    debug_load "$target" >/dev/null 2>&1 || die "调试环境 $target 不可用"
    dir="$(debug_get "$target" dir)"; home="$(debug_home "$target")"
  else
    entry="$(resolve_target "$target")"
    [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理，先 rdsh add <路径> --mode iso|link|body'
    dir="$(entry_field "$entry" 2)"; home="$(entry_field "$entry" 4)"
    local ver; ver="$(entry_field "$entry" 1)"
  fi
  [ -d "$dir" ] || die "检出不存在：$dir"

  if [ "$json" = 1 ]; then
    jq -cn --arg dir "$dir" --arg data "${home:-}" '{dir:$dir,data:$data}'
    return 0
  fi
  if [ "$exec_mode" = 1 ]; then
    log "环境 ${home:-（默认）}（检出 $dir）"
    ( cd "$dir" && DSH_HOME="${home:-}" exec "${args[@]}" )
    return 0
  fi
  if [ "$print" = 1 ]; then printf '%s\n' "$dir"; return 0; fi
  log "进入子 shell：$dir（DSH_HOME=${home:-（默认）}；exit 返回）"
  ( cd "$dir" && export DSH_HOME="${home:-}"; exec "${SHELL:-bash}" -i )
}

# ---- 子命令实现 ----
# run/start：默认后台化（systemd 用户单元，脱离终端与 DSH cgroup），端口默认递增；
# --foreground 回到"占着终端跑"的老行为（rdsh-restart.sh 与单元内部的调用走这条）。
cmd_start() {
  local dry=0 bg=1 noopen="" timeout="$LAUNCH_TIMEOUT" step=1 port="" explicit_port=0 takeover=0 debug_id="" a
  local -a raws=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --dry-run|-n ) dry=1 ;;
      --takeover ) takeover=1 ;;
      --debug ) shift; [ $# -gt 0 ] || die '--debug 需要一个调试环境 id'; debug_id="$1" ;;
      --no-log ) WEB_LOG=0 ;;
      --log ) WEB_LOG=1 ;;
      --foreground|--fg ) bg=0 ;;
      --background|--bg|-b ) bg=1 ;;
      --no-open ) noopen=1 ;;
      --open ) noopen=0 ;;
      --port ) shift; [ $# -gt 0 ] || die '--port 需要一个端口号'; port="$1"; explicit_port=1 ;;
      --port=* ) port="${a#--port=}"; explicit_port=1 ;;
      --step ) shift; [ $# -gt 0 ] || die '--step 需要数字'; step="$1" ;;
      --timeout ) shift; [ $# -gt 0 ] || die '--timeout 需要秒数'; timeout="$1" ;;
      -* ) die "未知选项：$a（用 rdsh help 看用法）" ;;
      * ) raws+=("$a") ;;
    esac
    shift
  done
  [ "${DSH_LAUNCH_DETACHED:-0}" = "1" ] && bg=0     # 防递归：单元内部一律前台
  if [ -n "$debug_id" ]; then
    debug_load "$debug_id" || die "没有调试环境 “$debug_id”（用 rdsh debug ls 看）"
  fi
  case "$step" in ''|*[!0-9]*) die "--step 需要非负整数，收到：$step" ;; esac
  case "$timeout" in ''|*[!0-9]*) die "--timeout 需要非负整数，收到：$timeout" ;; esac
  [ "$step" -ge 1 ] || die '--step 至少为 1'
  if [ -n "$port" ]; then case "$port" in *[!0-9]*) die "--port 需要数字，收到：$port" ;; esac; fi

  # ---- 选目标：无参数则走菜单（有 tty 才问）；支持一次给多个 ----
  if [ "${#raws[@]}" -eq 0 ]; then
    if has_tty; then
      list_entries >&2
      local defver; defver=$(entry_field "$(pick_default)" 1)
      printf '\n直接回车 = 默认 [1] %s；可一次给多个（空格分隔）：序号/版本/项目名/路径；q 退出。\n' "$defver" >&2
      printf '选择> ' >&2
      local sel=""; read -r sel || true
      sel=$(clean_input "$sel")
      printf '\n' >&2
      case "$sel" in q|Q ) echo '已取消'; exit 0 ;; esac
      if [ -n "$sel" ]; then raws=($sel); else raws=(""); fi
    else
      raws=("")
    fi
  fi
  if [ -z "$noopen" ]; then
    if [ "${#raws[@]}" -gt 1 ]; then noopen=1; else noopen=0; fi
  fi
  if [ "$noopen" = "1" ]; then NO_OPEN=1; else NO_OPEN=0; fi
  if [ "$bg" = "0" ] && [ "${#raws[@]}" -gt 1 ]; then
    die "前台模式只能启动 1 个目标（你要启动 ${#raws[@]} 个）：去掉 --foreground 走后台"
  fi

  # ---- 规划：条目 × 端口（先全部校验，再动手） ----
  local -a ents=() ports=()
  local t e p base="" i=0 conflict
  for t in "${raws[@]}"; do
    if [ "$i" -eq 0 ]; then
      if [ "$explicit_port" = "1" ]; then base="$port"; else base="$(next_port)"; fi
    else
      base=$((base + step))
    fi
    if [ "$explicit_port" = "1" ]; then p=$((port + i * step)); else p="$(port_free_from "$base")"; fi
    e="$(resolve_or_adopt "$t" "$p")"
    ents+=("$e"); ports+=("$p")
    i=$((i+1))
  done

  local -a keep_e=() keep_p=() note=()
  local bad=""
  i=0
  for e in "${ents[@]}"; do
    p="${ports[$i]}"
    local ehome; ehome="${ENTRY_HOME_OVERRIDE:-$(entry_field "$e" 4)}"
    conflict="$(home_conflict_port "$ehome")"
    local msg=""
    # --takeover：调用方声明"该 home / 该端口上的旧实例我马上会停掉"（rdsh-restart.sh 用）。
    # 真实占用仍会被 launch_entry 的 port_busy 复查挡住，不会静默双开。
    if [ "$takeover" = "1" ] && { [ -n "$conflict" ] || port_busy "$p"; }; then
      msg="! --takeover：该 home / 端口正被旧实例占用（调用方须先停掉它）"
    elif [ -n "$conflict" ]; then
      msg="✗ 数据目录已在端口 $conflict 上运行（同一 DSH_HOME 不能多开）"
      [ -z "$bad" ] && bad="数据目录 $ehome 已在端口 $conflict 上运行。同一 DSH_HOME 多开会互相写 workspace/settings —— 同版本多开请用 rdsh debug new。"
    elif port_busy "$p"; then
      if [ "$explicit_port" = "1" ]; then
        local why; why="$(port_owner_desc "$p")"
        msg="✗ 端口 $p 已被占用：$why"
        [ -z "$bad" ] && bad="127.0.0.1:$p 已被占用：$why。换 --port，或先 rdsh stop。"
      else
        local np; np="$(port_free_from $((p + 1)))"
        msg="! 端口 $p 被占，改用 $np"
        p="$np"
      fi
    fi
    note+=("$msg"); keep_e+=("$e"); keep_p+=("$p")
    i=$((i+1))
  done
  ents=("${keep_e[@]}"); ports=("${keep_p[@]}")

  # ---- 计划（这几行的格式被 rdsh-restart.sh grep 解析，勿改） ----
  echo "== 启动计划（${#ents[@]} 个） =="
  i=0
  for e in "${ents[@]}"; do
    log "启动版本: $(entry_field "$e" 1)"
    log "检出目录: $(entry_field "$e" 2)"
    log "监听端口: ${ports[$i]}"
    printf 'DSH_HOME  : %s\n' "${ENTRY_HOME_OVERRIDE:-$(entry_field "$e" 4)}"
    [ "$INSTANCE_KIND" = "debug" ] && printf '调试环境  : %s（kind=debug，status 里会单列）\n' "$INSTANCE_ID"
    [ -n "${note[$i]}" ] && printf '            %s\n' "${note[$i]}"
    i=$((i+1))
  done
  printf '模式: %s%s\n' "$([ "$bg" = "1" ] && echo '后台（systemd 用户单元）' || echo '前台（占终端）')" \
    "$([ "$noopen" = "1" ] && echo '，不自动开浏览器' || echo '')"
  if [ -n "$bad" ]; then
    warn "$bad"
    if [ "$dry" = "1" ]; then log '--dry-run：计划里有冲突，未启动任何东西。'; return 1; fi
    die '计划里有冲突，未启动任何东西。'
  fi
  if [ "$dry" = "1" ]; then log '--dry-run：到此为止，未启动任何东西。'; return 0; fi

  # ---- 前台：只支持单个目标 ----
  if [ "$bg" = "0" ]; then
    launch_entry "${ents[0]}" 0 "${ports[0]}"
    return 0
  fi

  # ---- 后台：逐个投递 + 等就绪 + 登记 ----
  local failed=0 notready=0 rc=0
  i=0
  for e in "${ents[@]}"; do
    launch_bg_one "$e" "${ports[$i]}" "$timeout" "$noopen" || {
      rc=$?
      if [ "$rc" = "3" ]; then notready=$((notready+1)); else failed=$((failed+1)); fi
    }
    i=$((i+1))
  done
  echo
  if [ "$failed" = "0" ] && [ "$notready" = "0" ]; then
    log "全部就绪（${#ents[@]} 个）。看实例：rdsh status；停止：rdsh stop（默认停端口最大的）"
    return 0
  fi
  # 退出码 = 最高严重度：真的没成(1) > 只是没确认就绪(3) > 全部就绪(0)
  [ "$failed" = "0" ] || warn "$failed 个实例**没起来**（投递失败 / 端口被占；其余不受影响）"
  if [ "$notready" != "0" ]; then
    warn "$notready 个实例**已投递、但未在 ${timeout}s 内确认就绪**（首次安装可能很慢，单元仍在后台跑）"
    warn "  → 确认最终成功：rdsh status   （或 ss -ltnp 看端口）"
  fi
  if [ "$failed" != "0" ]; then return 1; fi
  return 3
}

cmd_add() {  # add <路径> [--mode iso|link|body]
  [ $# -ge 1 ] || die "用法: rdsh add <检出路径> [--mode iso|link|body]"
  local path="" mode="" a
  for a in "$@"; do
    case "$a" in
      --mode ) mode=ask ;;
      iso|link|body ) mode="$a" ;;
      * ) path="$a" ;;
    esac
  done
  [ -d "$path" ] && [ -f "$path/package.json" ] || die "不是有效的 dsh 检出: $path"
  local e; e=$(entry_by_dir "$path")
  if [ -n "$e" ]; then log "已在管理中：$(entry_field "$e" 3)"; return 0; fi
  path=$(readlink -f "$path")
  if [ "$mode" = "ask" ] || [ -z "$mode" ]; then
    has_tty || die "用法: rdsh add <路径> --mode iso|link|body（非交互必须显式给模式）"
    mode=$(adopt_prompt "$path")
  fi
  adopt_and_entry "$path" "$mode" >/dev/null
  log '登记完成'
  # B7：纳入管理即登记账本 —— 同版本的又一份会在这里拿到次号，并把数据 home 写进 .map
  load_map; collect_entries; sort_entries 2>/dev/null || true
  state_record_install "$path" || warn '登记到账本失败（rdsh state --init 可补）'
}

cmd_list() { list_entries; printf '\n共 %d 个。启动：rdsh <序号|版本|项目名|路径>\n' "${#ENTRIES[@]}"; }

cmd_status() {
  echo '== 运行实例 =='
  local rows; rows="$(instances_live)"
  if [ -z "$rows" ]; then
    printf '  无（未发现由 dsh/rdsh 启动的 web 实例；默认端口 %s 空闲）\n' "$WEB_PORT"
  else
    local p pid ver dir data kind id unit started tag
    while IFS='|' read -r p pid ver dir data kind id unit started; do
      [ -n "$p" ] || continue
      tag="$kind"
      [ "$kind" = "debug" ] && tag="debug:${id:-?}"
      local here=""
      ancestor_chain_has "$pid" && here="   ← 你所在的实例"
      printf '  [%s] %-14s %-12s PID %s%s\n' "$p" "$ver" "$tag" "$pid" "$here"
      printf '        运行检出: %s\n' "$dir"
      printf '        DSH_HOME: %s\n' "${data:-（默认 ~/.dsh）}"
      printf '        URL: http://127.0.0.1:%s/    unit: %s    启动: %s\n' \
        "$p" "${unit:-（无，非 systemd 托管）}" "${started:-未知}"
    done <<< "$rows"
  fi
  echo
  echo '== 数据目录总览 =='
  local i=1 e ver dir data
  for e in "${ENTRIES[@]}"; do
    ver=$(entry_field "$e" 1); dir=$(entry_field "$e" 2); data=$(entry_field "$e" 4)
    printf '  [%d] %-14s 检出:%-10s 数据: %s (%s)\n' "$i" "$ver" "$(built_status "$dir")" "$data" "$(data_state "$data")"
    i=$((i+1))
  done
}

# ---------------- stop：停止实例 ----------------
# 默认 = 停"端口最大的那一个"（后进先出，与 run 的端口递增对称）；--all = 从最大端口往小全停。
# 唯一不可覆盖的红线：目标进程过不了归属校验就绝不碰。
cmd_stop() {
  local ORIG_ARGS=("$@")
  local all=0 dry=0 force=0 probe=0 port="" arg="" timeout="$STOP_TIMEOUT" delay="$STOP_DELAY" a
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --all|-a ) all=1 ;;
      --dry-run|-n ) dry=1 ;;
      --probe ) probe=1 ;;
      --force|-f|--yes|-y ) force=1 ;;
      --timeout ) shift; [ $# -gt 0 ] || die '--timeout 需要秒数'; timeout="$1" ;;
      --delay ) shift; [ $# -gt 0 ] || die '--delay 需要秒数'; delay="$1" ;;
      --port ) shift; [ $# -gt 0 ] || die '--port 需要端口号'; port="$1" ;;
      --port=* ) port="${a#--port=}" ;;
      -*) die "未知选项：$a（用 rdsh help 看用法）" ;;
      * ) arg="$a" ;;
    esac
    shift
  done
  case "$timeout" in ''|*[!0-9]*) die "--timeout 需要非负整数，收到：$timeout" ;; esac
  case "$delay"   in ''|*[!0-9]*) die "--delay 需要非负整数，收到：$delay" ;; esac

  local rows; rows="$(instances_live)"
  [ -n "$rows" ] || { log '没有在跑的 dsh 实例'; return 0; }

  # ---- 选目标 ----
  local sel="" p pid ver dir data kind id unit started n=0
  if [ -n "$port" ]; then
    case "$port" in ''|*[!0-9]*) die "--port 需要数字，收到：$port" ;; esac
    sel="$(printf '%s\n' "$rows" | awk -F'|' -v pp="$port" '$1==pp')"
    [ -n "$sel" ] || die "端口 $port 上没有在跑的 dsh 实例（用 rdsh status 看）"
  elif [ "$all" = "1" ]; then
    sel="$(printf '%s\n' "$rows" | sort -t'|' -k1,1nr)"
  elif [ -n "$arg" ]; then
    while IFS='|' read -r p pid ver dir data kind id unit started; do
      [ -n "$p" ] || continue
      if instance_matches "$arg" "$p" "$ver" "$dir" "$id"; then
        sel="$sel$p|$pid|$ver|$dir|$data|$kind|$id|$unit|$started"$'\n'
        n=$((n+1))
      fi
    done <<< "$rows"
    [ "$n" -gt 0 ] || die "没有匹配 “$arg” 的在跑实例（用 rdsh status 看）"
    [ "$n" -eq 1 ] || die "“$arg” 匹配到 $n 个实例，请改用 --port 指定"
  else
    # 默认：current 的实例；没有 current 实例才退回“端口最大”
    local _ce="" _cdir=""
    _ce="$(current_entry 2>/dev/null || true)"
    [ -n "$_ce" ] && _cdir="$(entry_field "$_ce" 2)"
    if [ -n "$_cdir" ]; then
      sel="$(printf '%s\n' "$rows" | awk -F'|' -v d="$_cdir" '$4==d' | sort -t'|' -k1,1nr | head -1)"
      [ -n "$sel" ] || die "current 版本没有在跑的实例；用 --all / --port N，或点名其他目标"
    else
      sel="$(printf '%s\n' "$rows" | sort -t'|' -k1,1nr | head -1)"
    fi
  fi

  # ---- 自杀检测（目标是不是本进程的祖先） ----
  local self_ports=""
  while IFS='|' read -r p pid ver dir data kind id unit started; do
    [ -n "$p" ] || continue
    ancestor_chain_has "$pid" && self_ports="$self_ports $p"
  done <<< "$sel"

  # ---- 计划 ----
  echo '== 停止计划 =='
  n=0
  local how
  while IFS='|' read -r p pid ver dir data kind id unit started; do
    [ -n "$p" ] || continue
    n=$((n+1))
    if [ -n "$unit" ]; then how="systemctl --user stop $unit"; else how="SIGTERM PID $pid"; fi
    printf '  %d) 端口 %s  %s  [%s%s]  %s\n' "$n" "$p" "$ver" "$kind" "${id:+:$id}" "$how"
  done <<< "$sel"
  [ -n "$self_ports" ] && warn "其中包含**你所在的实例**（端口：$self_ports）——停它会截断当前会话/终端"
  if [ "$dry" = "1" ]; then
    log '--dry-run：到此为止，未发任何信号。'
    return 0
  fi

  # ---- 自杀防护 + 逃生舱 ----
  # 需要投递到一次性单元的场景：① 目标包含自己（否则命令会被自己触发的关停杀掉）
  # ② --probe（照常投递，只验证链路）。已在单元里就不再投递（防递归）。
  local need_detach=0
  [ -n "$self_ports" ] && need_detach=1
  [ "$probe" = "1" ] && need_detach=1
  [ "${DSH_STOP_DETACHED:-0}" = "1" ] && need_detach=0

  if [ "$need_detach" = "1" ]; then
    if [ -n "$self_ports" ] && [ "$force" != "1" ]; then
      if has_tty; then
        printf '目标包含你所在的实例，确认停止请输入 yes > ' >&2
        local ans=""; read -r ans || true
        [ "$(clean_input "$ans")" = "yes" ] || die '已取消'
      else
        die '非交互环境拒绝自杀式停止（会截断当前会话）。确认无误请加 --force，或用 rdsh-restart.sh 重启。'
      fi
    fi
    local logf="$LOG_DIR/stop-$(date +%Y%m%d-%H%M%S).log" unitname
    unitname="$(detach_stop "$logf" "$timeout" "$delay" "${ORIG_ARGS[@]}")"
    if [ "$probe" = "1" ]; then
      log "已投递到 systemd 单元：$unitname（--probe：只验证投递链路，不发信号）"
    else
      log "已投递到 systemd 单元：$unitname（$delay 秒后停止端口$self_ports）"
      log '当前会话/终端即将被停掉 —— 这是预期的。'
    fi
    log "进度与结果看：$logf"
    return 0
  fi

  # ---- 执行 ----
  if [ "${DSH_STOP_PROBE:-0}" = "1" ] || [ "$probe" = "1" ]; then
    log "--probe：投递链路验证结束 —— 未发任何信号、未停止任何实例。"
    log "（若这是真跑，接下来会停止：$(printf '%s' "$sel" | awk -F'|' '{printf "%s ", $1}')）"
    return 0
  fi
  # 自杀/投递场景才需要缓冲：单元副本里自己不是 dsh 后代（self_ports 为空），
  # 所以必须把 DSH_STOP_DETACHED 也算进来，否则 --delay 会被静默跳过。
  if [ "$delay" -gt 0 ] && { [ -n "$self_ports" ] || [ "${DSH_STOP_DETACHED:-0}" = "1" ]; }; then
    log "等待 ${delay}s（给调用方落盘的时间）…"
    sleep "$delay"
  fi
  echo '== 执行 =='
  local failed=0
  while IFS='|' read -r p pid ver dir data kind id unit started; do
    [ -n "$p" ] || continue
    stop_one "$p" "$pid" "$ver" "$dir" "$kind" "$id" "$unit" "$timeout" || failed=$((failed+1))
  done <<< "$sel"
  echo
  if [ "$failed" = "0" ]; then log '停止完成'; else warn "$failed 个实例未能确认停止"; fi
  [ "$failed" = "0" ]
}

cmd_install() {
  local entry; entry=$(resolve_target "${1:-}")   # 省略目标 = current
  [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理，先运行: rdsh add <路径> --mode iso|link|body'
  ensure_built "$(entry_field "$entry" 2)"
}

# ---------------- uninstall：install 的反面（只退回"未安装"态） ----------------
# 语义（2026-09-29 设计、2026-11-05 落地）：只把 **node_modules** 与 **.installed** 移进回收站，
# 让检出回到"未安装"；**检出目录与数据 home 一律不动**。退役是 `rdsh retire`，两者别混。
# 默认只出计划（--apply 才动）；在跑的实例不许卸载（写入者运行时不动它的东西）。
cmd_uninstall() {
  local apply=0 a t entry key ver dir data ports srcs nm ins failed=0
  local -a targets=()
  for a in "$@"; do
    case "$a" in
      --apply|--yes|-y) apply=1 ;;
      --dry-run|-n)     apply=0 ;;
      -*) die "未知选项：$a（rdsh uninstall <目标…> [--dry-run|--apply]）" ;;
      *)  targets+=("$a") ;;
    esac
  done
  [ "${#targets[@]}" -gt 0 ] || targets=("$(entry_field "$(pick_default)" 3)")   # 省略目标 = current
  for t in "${targets[@]}"; do
    entry="$(resolve_target "$t")"
    [[ "$entry" == UNMANAGED:* ]] && die "未纳入管理的路径不能卸载：${entry#UNMANAGED:}（先用 rdsh add 纳入，或手工处理）"
    key="$(entry_key "$entry")"; ver="$(entry_field "$entry" 1)"
    dir="$(entry_field "$entry" 2)"; data="$(entry_field "$entry" 4)"
    echo
    log "卸载评估：$key（版本 $ver）"
    printf '  检出：%s\n' "$dir"
    printf '  数据：%s（**不动**）\n' "$data"
    ports="$(retire_live_ports "$dir" "$data")"
    if [ -n "$ports" ]; then
      warn "正在运行（端口 $ports）→ **拒绝卸载**。先停：rdsh stop --port $(printf '%s' "$ports" | awk '{print $1}')"
      failed=$((failed+1)); continue
    fi
    nm="$dir/node_modules"; ins="$dir/.installed"
    srcs=()
    [ -e "$nm" ] && srcs+=("$nm")
    [ -e "$ins" ] && srcs+=("$ins")
    if [ "${#srcs[@]}" -eq 0 ]; then
      log "  已经是未安装态（没有 node_modules / .installed），无需处理"
      continue
    fi
    printf '  将移走：%s\n' "${srcs[*]}"
    if [ "$apply" != "1" ]; then
      log "  计划（未执行）：移进回收站；**检出与数据保持原样**。执行：rdsh uninstall $t --apply"
      continue
    fi
    if ! trash_mv --label "uninstall-$key" --reason "uninstall $key：退回未安装态（检出与数据未动）" "${srcs[@]}"; then
      warn "回收失败：$key"; failed=$((failed+1)); continue
    fi
    log "  已移进回收站：${TRASH_LAST_DEST:-（用 rdsh trash ls 查看）}"
    state_journal uninstall "$key" "卸载：移走 node_modules/.installed（检出与数据未动）"
    log "  完成。重新安装：rdsh install $t"
  done
  if [ "$apply" != "1" ]; then
    log '以上为计划（默认 dry-run）。真卸载加 --apply。'
  fi
  [ "$failed" = "0" ] || { warn "$failed 个目标未卸载"; return 1; }
}

