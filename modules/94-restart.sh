#!/bin/bash
# =============================================================================
# rdsh 模组：restart — 重启与唤醒台账
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=restart
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=重启与唤醒台账
# rdsh-module: command=restart:cmd_restart
# rdsh-module: command=wake:cmd_wake
# rdsh-module: end

# ---------------- restart / wake：重启与"唤醒台账"（B9：把重启能力显式纳入 rdsh） ----------------
# 分工（作法）：**功能靠脚本，界面靠插件**。
#   真正干活的一直是 rdsh-restart.sh（systemd-run 逃逸舱 + 等端口 + 无人值守 headless 接手）；
#   dsh 插件只提供工具/命令/按钮与审批。这里把它的入口与"唤醒台账"在 rdsh 侧显式化，
#   于是不依赖 dsh 也能重启、也能看清"重启后要续转什么"。
WAKES_DIR_NAME="wake"     # 与 reboot 插件约定的台账目录：<数据 home>/wake/<sessionId>.json

# ---- 唤醒台账的写入/撤销（B13：把"重启 + 续转"完整收进 rdsh，门面只需要一个头）
wake_dir_of() {  # <数据 home> → 台账目录
  printf '%s/wake' "${1%/}"
}

wake_last_result=""
wake_last_error=""
wake_write() {  # <数据 home> <会话id> <提示词> <原因> <登记人> → 0/1（结果在 $wake_last_*）
  local data="$1" sid="$2" prompt="$3" reason="${4:-manual}" who="${5:-rdsh}"
  wake_last_result=""; wake_last_error=""
  if [ -z "$data" ] || [ -z "$sid" ] || [ -z "$prompt" ]; then
    wake_last_error="参数不全（data/session/prompt 都要）"; return 1
  fi
  local d; d="$(wake_dir_of "$data")"
  mkdir -p "$d" || { wake_last_error="建不了台账目录：$d"; return 1; }
  chmod 700 "$d" 2>/dev/null || true
  local file="$d/$(printf '%s' "$sid" | tr -c 'A-Za-z0-9._-' '_').json"
  local now; now="$(date +%s)000"
  local tmp="$file.tmp.$$"
  # 用 jq 生成 JSON（rdsh 已依赖 jq）：**手写转义太脆**，提示词里一个引号就能写坏台账
  command -v jq >/dev/null 2>&1 || { wake_last_error='需要 jq 来写台账（rdsh 依赖项）'; return 1; }
  if ( umask 077; jq -cn --arg sid "$sid" --arg prompt "$prompt" --arg reason "$reason" --arg who "$who"         --argjson now "$now"         '{version:1, sessionId:$sid, prompt:$prompt, reason:$reason, createdAt:$now,
          maxAttempts:3, attempts:0, createdBy:$who}' > "$tmp" ); then
    mv -f "$tmp" "$file" || { wake_last_error="写台账失败：$file"; return 1; }
    wake_last_result="$file"
    return 0
  fi
  wake_last_error="写台账失败：$file"
  return 1
}

wake_remove() {  # <数据 home> <会话id|文件> → 0/1（**移进回收站**，不 rm）
  local data="$1" sid="$2" d file
  d="$(wake_dir_of "$data")"
  if [ -e "$sid" ]; then file="$sid"; else
    file="$d/$(printf '%s' "$sid" | tr -c 'A-Za-z0-9._-' '_').json"
  fi
  if [ ! -e "$file" ]; then wake_last_error="台账里没有：$file"; return 1; fi
  if trash_mv --label "wake-$(basename "$file" .json)" --reason "从唤醒台账撤销（rdsh wake del）" "$file" >/dev/null 2>&1; then
    wake_last_result="$file"; return 0
  fi
  wake_last_error="撤不动（回收站失败）：$file"; return 1
}

json_escape() {  # 仅用于极少数非 jq 场合的兜底（台账走 jq）
  printf '%s' "$1"
}

wake_home_for_target() {  # [<目标>] → 数据 home；来源会打到 stderr（可追溯）
  # 回退顺序（2026-09-30 修）：显式目标 → **账本 current** → 在跑实例。
  # 为什么把账本放前面：隔离环境里账本也是隔离的，而 `instances_live` 读的是 `ss`（真机真相层，
  # 隔离不掉）—— 顺序错了就会把台账写进真机 home（实测踩过）。
  local who="${1:-}" e
  if [ -n "$who" ]; then
    e="$(resolve_target "$who" 2>/dev/null || true)"
    case "$e" in
      UNMANAGED:*|"") : ;;
      *) log "  唤醒台账目标：$who → $(entry_field "$e" 4)（显式目标）" >&2; entry_field "$e" 4; return 0 ;;
    esac
  fi
  local k; k="$(state_current_key 2>/dev/null || true)"
  if [ -n "$k" ]; then
    local kd; kd="$(state_kv_get "$k" data)"
    [ -n "$kd" ] && { log "  唤醒台账目标：$k → $kd（账本 current）" >&2; printf '%s' "$kd"; return 0; }
  fi
  local row; row="$(instances_live | sed -n '1p')"
  if [ -n "$row" ]; then
    local _p _pid _v _d data _k _i _u _s
    IFS='|' read -r _p _pid _v _d data _k _i _u _s <<< "$row"
    [ -n "$data" ] && { log "  唤醒台账目标：在跑实例 → $data" >&2; printf '%s' "$data"; return 0; }
  fi
  return 1
}

cmd_restart() {
  local log="" a wake_text="" wake_sid="" wake_target=""
  local -a pass=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --wake) shift; wake_text="${1:-}" ;;
      --wake=*) wake_text="${a#--wake=}" ;;
      --session) shift; wake_sid="${1:-}" ;;
      --session=*) wake_sid="${a#--session=}" ;;
      --log) shift; log="${1:-}" ;;
      --log=*) log="${a#--log=}" ;;
      --dry-run|-n|--probe|--force|--no-detach) pass+=("$a") ;;
      --delay|--timeout) pass+=("$a"); shift; pass+=("${1:-}") ;;
      --delay=*|--timeout=*) pass+=("$a") ;;
      -*) die "未知选项：$a（rdsh restart [<目标>] [--dry-run] [--probe] [--delay N] [--timeout N] [--force] [--no-detach] [--log <文件>]）" ;;
      *) pass+=("$a"); [ -z "$wake_target" ] && wake_target="$a" ;;
    esac
    shift || true
  done
  local script="$MANAGE_ROOT/rdsh-restart.sh"
  [ -f "$script" ] || die "找不到重启脚本：$script"
  # 输出落点：脚本在"由 systemd 单元托管的 dsh 里"跑时会把输出重定向到日志文件
  # （INVOCATION_ID 存在即视为单元内），stdout 会**静默**——所以这里显式给一个日志路径，
  # 调用后再把日志尾部路出来，免得用户以为命令没反应。
  local deflog="$LOG_DIR/restart-$(date +%Y%m%d-%H%M%S).log"
  [ -f "$(dirname "$deflog")" ] || mkdir -p "$(dirname "$deflog")" 2>/dev/null || true
  local uselog="${log:-$deflog}"
  # --wake：重启前登记"重启后要继续做什么"（门面一个工具即可驱动"重启 + 续转"）
  if [ -n "$wake_text" ]; then
    [ -n "$wake_sid" ] || die '--wake 需要同时给 --session <会话id>（续转要指名会话）'
    local wdata=""
    # 目标要取"第一个非选项参数"（--dry-run/--probe 等也会进 pass，pass[0] 未必是目标）
    wdata="$(wake_home_for_target "$wake_target" 2>/dev/null || true)"
    if [ -z "$wdata" ]; then
      # 登记失败**不阻塞重启**（重启才是这条命令的主职责）
      warn "找不到数据 home（未给版本目标、也没有在跑实例）→ 跳过唤醒登记，重启照常"
    elif wake_write "$wdata" "$wake_sid" "$wake_text" "restart" "rdsh restart --wake"; then
      log "已登记唤醒台账：$wake_last_result（重启后由 boot 钩子消费；无人值守时 rdsh-restart.sh 接手）"
      state_journal wake "$wake_sid" "重启前登记：$wake_last_result"
    else
      warn "唤醒登记失败：$wake_last_error（重启照常进行）"
    fi
  fi
  log "转发到 $script（真正的重启逻辑在那；本命令只是 rdsh 的统一入口）"
  log "输出落点：$uselog"
  local rc=0
  DSH_RESTART_LOG="$uselog" bash "$script" "${pass[@]:-}" || rc=$?
  if [ -f "$uselog" ]; then
    printf '  ── 日志尾部（%s）──\n' "$uselog"
    tail -12 "$uselog" | sed 's/^/  /'
  fi
  return "$rc"
}

wake_files() {  # 所有已管理数据 home 下的唤醒台账文件（每行一条绝对路径）
  local e home
  for e in "${ENTRIES[@]:-}"; do
    [ -n "$e" ] || continue
    home="$(entry_field "$e" 4)"
    [ -d "$home/$WAKES_DIR_NAME" ] || continue
    find "$home/$WAKES_DIR_NAME" -maxdepth 1 -name '*.json' -type f 2>/dev/null | sort || true
  done
}

cmd_wake() {
  local sub="${1:-ls}"
  if [ $# -gt 0 ]; then shift; fi
  case "$sub" in
    ls|list)
      local f n=0
      log "唤醒台账（重启/排程后要续转的会话；由 dsh 插件或 rdsh 写入，这里只读）"
      while IFS= read -r f; do
        [ -n "$f" ] || continue
        n=$((n+1))
        if command -v jq >/dev/null 2>&1; then
          printf '  %s\n' "$(jq -r '"    会话 \(.sessionId)  原因 \(.reason)  登记 \((.createdAt/1000|todate))  尝试 \(.attempts)/\(.maxAttempts)  由 \(.createdBy)"' "$f" 2>/dev/null || printf '    %s' "$f")"
          printf '      提示：%s\n' "$(jq -r '.prompt // ""' "$f" 2>/dev/null | head -1 | cut -c1-100)"
          local nb; nb="$(jq -r '.notBefore // empty' "$f" 2>/dev/null || true)"
          [ -n "$nb" ] && printf '      不早于：%s\n' "$(date -d "@$((nb/1000))" '+%F %T' 2>/dev/null || printf '%s' "$nb")"
        else
          printf '  %s（%s 字节；装 jq 可格式化）\n' "$f" "$(stat -c %s "$f" 2>/dev/null || echo '?')"
        fi
      done < <(wake_files)
      [ "$n" = "0" ] && printf '  （空）\n'
      printf '  台账落点：<数据 home>/%s/<会话id>.json\n' "$WAKES_DIR_NAME"
      ;;
    add)
      # rdsh wake add <会话id> <提示词> [--target <版本>] [--reason <文字>] [--dry-run]
      local sid="" prompt="" who="" reason="manual" dry=0
      local -a rest=()
      while [ $# -gt 0 ]; do
        case "$1" in
          --target) shift; who="${1:-}" ;;
          --target=*) who="${1#--target=}" ;;
          --reason) shift; reason="${1:-}" ;;
          --reason=*) reason="${1#--reason=}" ;;
          --dry-run|-n) dry=1 ;;
          -*) die "未知选项：$1（rdsh wake add <会话id> <提示词> [--target <版本>] [--reason <文字>] [--dry-run]）" ;;
          *) rest+=("$1") ;;
        esac
        shift || true
      done
      sid="${rest[0]:-}"; prompt="${rest[1]:-}"
      [ -n "$sid" ] && [ -n "$prompt" ] || die '用法: rdsh wake add <会话id> <提示词> [--target <版本>] [--reason <文字>] [--dry-run]'
      local data; data="$(wake_home_for_target "$who")" || die '找不到数据 home（用 --target <版本> 指定）'
      if [ "$dry" = "1" ]; then
        log "[dry-run] 将登记唤醒（不落盘）："
        log "  数据 home：$data"
        log "  会话：$sid   原因：$reason"
        log "  提示词：$prompt"
        log "  执行：rdsh wake add $(printf '%q ' "$sid" "$prompt")（去掉 --dry-run）"
        return 0
      fi
      if wake_write "$data" "$sid" "$prompt" "$reason" "rdsh wake add"; then
        log "已登记唤醒：$wake_last_result"
        log "  该数据 home 的 boot 钩子（reboot 插件）会在下次启动消费它；无人值守时 rdsh-restart.sh 也会接手"
        state_journal wake "$sid" "登记（$reason）：$wake_last_result"
      else
        die "登记失败：$wake_last_error"
      fi
      ;;
    del|remove|rm)
      local sid="${1:-}" who="" dry=0
      while [ $# -gt 0 ]; do
        case "$1" in
          --target) shift; who="${1:-}" ;;
          --target=*) who="${1#--target=}" ;;
          --dry-run|-n) dry=1 ;;
          -*) : ;;
          *) [ -z "$sid" ] && sid="$1" ;;
        esac
        shift || true
      done
      [ -n "$sid" ] || die '用法: rdsh wake del <会话id|台账文件> [--target <版本>] [--dry-run]'
      local data2; data2="$(wake_home_for_target "$who")" || die '找不到数据 home（用 --target <版本> 指定）'
      if [ "$dry" = "1" ]; then
        log "[dry-run] 将撤销唤醒（不落盘）：会话 $sid；数据 home：$data2"
        log "  执行：rdsh wake del $sid（去掉 --dry-run）"
        return 0
      fi
      if wake_remove "$data2" "$sid"; then
        log "已撤销（移进回收站）：$wake_last_result"
        state_journal wake "$sid" "撤销：$wake_last_result"
      else
        die "撤销失败：$wake_last_error"
      fi
      ;;
    show)
      local id="${1:?用法: rdsh wake show <会话id>}"
      local hit=""
      while IFS= read -r f; do case "$(basename "$f")" in *"$id"*) hit="$f" ;; esac; done < <(wake_files)
      [ -n "$hit" ] || die "台账里没有匹配 “$id” 的会话"
      log "台账：$hit"
      if command -v jq >/dev/null 2>&1; then jq . "$hit"; else cat "$hit"; fi
      ;;
    -h|--help|help)
      cat <<'USAGE'
rdsh wake —— 只看唤醒台账（问："重启后会续转什么"）

用法:
  rdsh wake add <会话id> <提示词> 登记「重启后继续做什么」（--target 指定版本；--dry-run 只出计划）
  rdsh wake del <会话id>       撤销登记（**移进回收站**，不 rm；--dry-run 只出计划）
  rdsh wake ls                 列出所有唤醒条目（会话/原因/登记时间/尝试次数/提示摘要）
  rdsh wake show <会话id>      看某条的完整 JSON

说明: 台账由 dsh 插件（reboot）或 rdsh 写入，目录 <数据 home>/wake/<会话id>.json；
      本命令**只读**。真正重启走 `rdsh restart`（转发 rdsh-restart.sh）。
USAGE
      ;;
    *) die '用法: rdsh wake [ls|show <会话id>]' ;;
  esac
}

