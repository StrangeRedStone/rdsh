#!/bin/bash
# =============================================================================
# rdsh 模组：du — 衍生物账本与唯一真删路径
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=du
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=衍生物账本与唯一真删路径
# rdsh-module: command=du:cmd_du
# rdsh-module: end

# ---------------- du：rdsh 衍生物账本（默认只列不删） ----------------
# "退役要真释放磁盘"的另一半：只把东西挪进回收站，盘永远不释放。这里给一张账：
#   回收站 / 备份快照 / 调试沙箱 / fetch 临时 / 实例注册表陈旧项 / 启动日志
# 原则：**默认只列**；`--purge` 才是真删，且必须带 `--older-than Nd`（trash 可省，表示全清），
#       小于 TRASH_KEEP_DAYS(默认 7) 的回收项还要 `--force`；没有 `--yes` 只预览。
du_size()   { [ -e "$1" ] || { printf '0'; return 0; }; du -sh "$1" 2>/dev/null | cut -f1 || echo '-'; }
du_count()  {  # <glob 展开后的路径...> → 存在的项数。**不要用 `ls ... | wc -l`**：
               # glob 无匹配时 ls 退 2，管道 + pipefail 会让 set -e 静默退出（本批踩到过）
  local n=0 p
  for p in "$@"; do [ -e "$p" ] || [ -L "$p" ] && n=$((n+1)); done
  printf '%s' "$n"
}
du_size_paths() {  # <路径...> → 合计体积（无匹配输出 0）；别拿父目录的体积充当某一类的体积
  local -a xs=()
  local p
  for p in "$@"; do [ -e "$p" ] || [ -L "$p" ] && xs+=("$p"); done
  [ "${#xs[@]}" -gt 0 ] || { printf '0'; return 0; }
  du -sch "${xs[@]}" 2>/dev/null | tail -1 | cut -f1 || printf '?'
}
du_oldest() { find "$1" -mindepth 1 -maxdepth 1 2>/dev/null | sort | head -1 | xargs -r stat -c '%y' 2>/dev/null | cut -d' ' -f1; }
du_age_days() {  # <YYYY-MM-DD> → 天数（解析不了输出 -1）
  local d="$1"; [ -n "$d" ] || { echo -1; return; }
  local t; t="$(date -d "$d" +%s 2>/dev/null || echo '')"
  [ -n "$t" ] || { echo -1; return; }
  echo $(( ( $(date +%s) - t ) / 86400 ))
}
du_trash_at() { sed -nE 's/^at=(.*)T.*$/\1/p' "$1/.rdsh-trash.kv" 2>/dev/null | tail -1 || true; }

du_report_trash() {
  if [ ! -d "$TRASH_ROOT" ]; then printf '  %-12s %s\n' '回收站' '（空）'; return 0; fi
  local d n=0
  printf '  %-12s %-8s %s\n' '回收站' "$(du_size "$TRASH_ROOT")" "$TRASH_ROOT"
  for d in "$TRASH_ROOT"/*/; do
    [ -d "$d" ] || continue
    n=$((n+1))
    local name at label total reason restored
    name="$(basename "$d")"
    at="$(sed -nE 's/^at=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null | tail -1 || true)"
    label="$(sed -nE 's/^label=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null | tail -1 || true)"
    total="$(sed -nE 's/^total=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null | tail -1 || true)"
    reason="$(sed -nE 's/^reason=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null | tail -1 || true)"
    restored="$(sed -nE 's/^restored_at=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null | tail -1 || true)"
    printf '      %-34s %-7s %-11s %s%s\n' "$name" "${total:--}" "${at%%T*}" "${reason:--}" \
      "$([ -n "$restored" ] && printf '  [已还原 %s]' "${restored%%T*}")"
    local o
    while IFS= read -r o; do
      [ -n "$o" ] && printf '        ← %s\n' "$o"
    done < <(sed -nE 's/^orig\.[0-9]+=(.*)$/\1/p' "$d/.rdsh-trash.kv" 2>/dev/null || true)
  done
  [ "$n" = "0" ] && printf '      %s\n' '（没有回收条目）'
  return 0
}

cmd_du() {
  local purge="" older="" yes=0 force=0 json=0 a
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --purge) shift; purge="${1:-}" ;;
      --purge=*) purge="${a#--purge=}" ;;
      --older-than) shift; older="${1:-}" ;;
      --older-than=*) older="${a#--older-than=}" ;;
      --yes|-y) yes=1 ;;
      --force) force=1 ;;
      --json) json=1 ;;
      -*) die "未知选项：$a（rdsh du [--purge <类>] [--older-than Nd] [--yes] [--force]）" ;;
      *) die "多余参数：$a" ;;
    esac
    shift || true
  done
  case "$purge" in
    ""|trash|backup|fetch|stale|logs) ;;
    debug) die '调试沙箱请走 rdsh debug rm（它会先停实例、且只认带清单的环境），不要用 du --purge 绕过它' ;;
    *) die "未知类别：$purge（可选：trash / backup / fetch / stale / logs）" ;;
  esac
  if [ -n "$older" ]; then
    case "${older%d}" in ''|*[!0-9]*) die "--older-than 形如 30d（收到：$older）" ;; esac
  fi
  local n_trash n_backup n_debug n_fetch n_stale n_logs
  n_trash="$(du_count "$TRASH_ROOT"/*/)"
  n_backup="$(du_count "$BACKUP_ROOT"/*/)"
  n_debug="$(du_count "$DEBUG_ROOT"/*/)"
  n_fetch="$(du_count "$MANAGE_ROOT"/.fetch-*)"
  n_stale="$(du_count "$RUN_DIR"/stale/*)"
  n_logs="$(du_count "$LOG_DIR"/web-*.log)"

  if [ "$json" = "1" ]; then
    printf '{"trash":{"count":%s,"size":"%s","root":"%s"},"backup":{"count":%s,"size":"%s"},"debug":{"count":%s,"size":"%s"},"fetch_tmp":{"count":%s,"size":"%s"},"run_stale":{"count":%s,"size":"%s"},"logs":{"count":%s,"size":"%s"}}\n' \
      "$n_trash" "$(du_size "$TRASH_ROOT")" "$TRASH_ROOT" \
      "$n_backup" "$(du_size "$BACKUP_ROOT")" "$n_debug" "$(du_size "$DEBUG_ROOT")" \
      "$n_fetch" "$(du_size_paths "$MANAGE_ROOT"/.fetch-*)" "$n_stale" "$(du_size_paths "$RUN_DIR"/stale/*)" \
      "$n_logs" "$(du_size_paths "$LOG_DIR"/web-*.log)"
    return 0
  fi

  log "rdsh 衍生物账本（默认只列不删；真删要 --purge）+ [--older-than Nd] + --yes"
  echo
  du_report_trash
  printf '  %-12s %-8s %-6s 最老：%s\n' '备份快照' "$(du_size "$BACKUP_ROOT")" "$n_backup 个目录" "$(du_oldest "$BACKUP_ROOT")"
  printf '  %-12s %-8s %-6s （删除请用 rdsh debug rm）\n' '调试沙箱' "$(du_size "$DEBUG_ROOT")" "$n_debug 个环境"
  printf '  %-12s %-8s %-6s 半成品检出\n' 'fetch 临时' "$(du_size_paths "$MANAGE_ROOT"/.fetch-*)" "$n_fetch 个残留"
  printf '  %-12s %-8s %-6s 过期注解\n' '注册表陈旧' "$(du_size_paths "$RUN_DIR"/stale/*)" "$n_stale 个"
  printf '  %-12s %-8s %-6s （清理：rdsh logs --clean）\n' '启动日志' "$(du_size_paths "$LOG_DIR"/web-*.log)" "$n_logs 个"
  echo
  printf '  分区余量：%s\n' "$(df -h "$BASE" 2>/dev/null | tail -1 | awk '{print $4" 可用（"$5" 已用）"}')"

  [ -n "$purge" ] || { echo; log "只读模式。真删示例：rdsh du --purge trash --older-than 30d --yes"; return 0; }

  # ---- purge：先列"将删什么"，再要 --yes ----
  local -a victims=()
  local p age
  case "$purge" in
    trash)
      for p in "$TRASH_ROOT"/*/; do
        [ -d "$p" ] || continue
        if [ -n "$older" ]; then
          age="$(du_age_days "$(du_trash_at "$p")")"
          [ "$age" -ge "${older%d}" ] 2>/dev/null && victims+=("$p")
        else
          victims+=("$p")
        fi
      done ;;
    backup)
      if [ -z "$older" ]; then
        warn 'backup 必须给 --older-than Nd（备份是资产，不点名的删除不许裸跑）—— 本次只列不删'
        for p in "$BACKUP_ROOT"/*/; do [ -d "$p" ] && printf '    %-10s %s\n' "$(du_size "$p")" "$p"; done
        return 1
      fi
      for p in "$BACKUP_ROOT"/*/; do
        [ -d "$p" ] || continue
        age="$(du_age_days "$(stat -c '%y' "$p" 2>/dev/null | cut -d' ' -f1)")"
        [ "$age" -ge "${older%d}" ] 2>/dev/null && victims+=("$p")
      done ;;
    fetch)
      if [ -z "$older" ]; then
        warn 'fetch 必须给 --older-than Nd（避免删掉正在进行的下载）—— 本次只列不删'
        for p in "$MANAGE_ROOT"/.fetch-*; do [ -e "$p" ] && printf '    %-10s %s\n' "$(du_size "$p")" "$p"; done
        return 1
      fi
      for p in "$MANAGE_ROOT"/.fetch-*; do
        [ -e "$p" ] || continue
        age="$(du_age_days "$(stat -c '%y' "$p" 2>/dev/null | cut -d' ' -f1)")"
        [ "$age" -ge "${older%d}" ] 2>/dev/null && victims+=("$p")
      done ;;
    stale)
      for p in "$RUN_DIR"/stale/*; do
        [ -e "$p" ] || continue
        victims+=("$p")
      done ;;
    logs)
      warn '日志请用 rdsh logs --clean（它按设计只清内容、不删文件）'
      return 1 ;;
  esac
  if [ "${#victims[@]}" -eq 0 ]; then
    warn "没有符合条件的项（类别 $purge$([ -n "$older" ] && printf '，年龄 ≥ %s' "$older")）"
    return 0
  fi
  local v
  for v in "${victims[@]}"; do printf '    %-10s %s\n' "$(du_size "$v")" "$v"; done
  echo
  if [ "$yes" != "1" ]; then
    log "预览模式（没有 --yes）：上面就是要真删的 ${#victims[@]} 项。真删：加 --yes"
    return 0
  fi
  local failed=0 keepd="$TRASH_KEEP_DAYS"
  for v in "${victims[@]}"; do
    case "$v" in
      "$TRASH_ROOT"/*|"$BACKUP_ROOT"/*|"$RUN_DIR"/stale/*|"$MANAGE_ROOT"/.fetch-*) ;;
      *) warn "拒绝删除白名单外的路径：$v"; failed=$((failed+1)); continue ;;
    esac
    if [ "$purge" = "trash" ]; then
      local age_d; age_d="$(du_age_days "$(du_trash_at "$v")")"
      if [ "${age_d:--1}" -ge 0 ] && [ "$age_d" -lt "$keepd" ] && [ "$force" != "1" ]; then
        warn "跳过（$age_d 天 < ${keepd} 天，要删加 --force）：$(basename "$v")"; continue
      fi
    fi
    chmod -R u+w "$v" 2>/dev/null || true     # 只读快照删不动 → 先解锁再删
    rm -rf "$v" && log "已删除：$v" || { warn "删除失败：$v"; failed=$((failed+1)); }
  done
  ( umask 077; printf '%s|purge|%s|older=%s force=%s\n' "$(date -Is)" "$purge" "${older:-无}" "$force" >> "$TRASH_INDEX" )
  if [ "$failed" = "0" ]; then
    log 'purge 完成'
    printf '  释放后分区余量：%s\n' "$(df -h "$BASE" 2>/dev/null | tail -1 | awk '{print $4" 可用"}')"
  else
    warn "$failed 项未删除"; return 1
  fi
}

