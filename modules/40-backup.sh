#!/bin/bash
# =============================================================================
# rdsh 模组：backup — 数据 home 与状态账本的本地快照
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=backup
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=数据 home 与状态账本的本地快照
# rdsh-module: command=backup:cmd_backup
# rdsh-module: end

# ---------------- backup：数据 home 与状态账本 的**本地**快照 ----------------
# 为什么是本地：会话数据（sessions/storages/workspace.json）不进任何仓库（隐私），
# 恢复只从本地指定目录读。state 账本同理（用户 2026-09-29 裁定）。
# 两种模式：
#   --full（默认，兼容旧行为）  cp -a 全量
#   --snapshot                 rsync -a --link-dest=<上一份> → 未变化的文件是**硬链接**，
#                              只存变化，GB 级数据天天跑才可持续
# 布局：$BACKUP_ROOT/snapshots/<版本>/<时间戳>/{MANIFEST.kv, 文件…}
#       $BACKUP_ROOT/state-snapshots/<时间戳>/{MANIFEST.kv, 账本…}
backup_stamp() { date +%Y%m%d-%H%M%S; }
snap_dir_of()  { printf '%s/%s' "$SNAP_ROOT" "$1"; }
snap_latest()  { ls -1dt "$(snap_dir_of "$1")"/*/ 2>/dev/null | sed -n '1p' || true; }
snap_count()   { du_count "$(snap_dir_of "$1")"/*/; }
snap_files()   { [ -d "$1" ] || { printf '0'; return 0; }; find "$1" -mindepth 1 -type f ! -name MANIFEST.kv 2>/dev/null | wc -l; }
snap_meta()    { [ -d "$1" ] || return 0; find "$1" -type f -printf '%P\t%s\t%T@\n' 2>/dev/null | sort; }

snap_manifest() {  # <快照目录> <字段> → 值
  sed -nE "s/^$2=(.*)$/\1/p" "$1/MANIFEST.kv" 2>/dev/null | tail -1
}

snap_write_manifest() {  # <快照目录> <键> <版本> <源> <模式> [link-dest]
  # 快照按**对象键**归档（不是版本号）：同版本多份（-2/-3）的备份绝不能混在一起
  local d="$1" key="$2" ver="$3" src="$4" mode="$5" ld="${6:-}"
  local n sz
  n="$(snap_files "$d")"          # snap_files 已排除 MANIFEST.kv（别在这里再减 1）
  sz="$(du -sh "$d" 2>/dev/null | cut -f1 || echo '?')"
  ( umask 077
    { printf 'key=%s\nversion=%s\nat=%s\nsource=%s\nmode=%s\nlink_dest=%s\nfiles=%s\nsize=%s\n' \
        "$key" "$ver" "$(date -Is)" "$src" "$mode" "$ld" "$n" "$sz"
    } > "$d/MANIFEST.kv" )
}

snap_verify() {  # <快照目录> → 0 一致 / 1 有差异；打印核查了几个文件
  local d="$1"
  [ -d "$d" ] || { warn "不是目录：$d"; return 1; }
  [ -f "$d/MANIFEST.kv" ] || { warn "缺 MANIFEST.kv（不是 rdsh 快照？）：$d"; return 1; }
  local src mode files_claim
  src="$(snap_manifest "$d" source)"; mode="$(snap_manifest "$d" mode)"; files_claim="$(snap_manifest "$d" files)"
  local n_snap; n_snap="$(snap_files "$d")"
  log "核查快照：$d（模式 ${mode:-?}，源 ${src:-?}）"
  printf '  快照内文件：%s 个（清单记 %s 个）\n' "$n_snap" "${files_claim:-?}"
  local bad=0
  [ "$n_snap" = "${files_claim:-$n_snap}" ] || { warn '文件数与清单不符'; bad=1; }
  # **内部一致性**（判据的基石）：MANIFEST 是最后写的，快照定稿后不该再有文件比它新。
  # 这条既能抓"快照被就地改动"，又不会被"源在快照之后正常变化"误伤 ——
  # 所以不用"快照 vs 源"的差异当失败（那是不可靠的判据，源变了差异自然有）。
  local touched=""
  touched="$(find "$d" -type f ! -name MANIFEST.kv -newer "$d/MANIFEST.kv" 2>/dev/null | wc -l)"
  if [ "${touched:-0}" = "0" ]; then
    printf '  [ok] %s 个文件都在定稿时间之前（快照未被就地改动）\n' "$n_snap"
  else
    warn "$touched 个文件比 MANIFEST 还新 → 快照定稿后被改动过（或源在快照后又在同路径写过）"
    find "$d" -type f ! -name MANIFEST.kv -newer "$d/MANIFEST.kv" 2>/dev/null | sed -n '1,5p' | sed 's/^/      /'
    bad=1
  fi
  local unreadable; unreadable="$(find "$d" -type f ! -readable 2>/dev/null | wc -l)"
  [ "${unreadable:-0}" = "0" ] || { warn "$unreadable 个文件不可读"; bad=1; }
  if [ -d "$src" ]; then
    # 与源比对只作**参考信息**，不当失败判据
    local ndiff
    ndiff="$(diff <(snap_meta "$src") <(snap_meta "$d") 2>/dev/null | grep -c '^[<>]' || true)"
    printf '  参考：与源逐文件比（体积+mtime）%s 行不同（源在快照后可能正常变过，不代表快照坏了）\n' "${ndiff:-0}"
  else
    printf '  源已不在（%s）→ 只做内部一致性核查\n' "${src:-?}"
  fi
  return "$bad"
}

snap_prune() {  # <版本> <保留份数>：超出的挪进回收站（永不 rm）
  local ver="$1" keep="$2" i=0 d
  case "$keep" in ''|*[!0-9]*) die "--keep 需要正整数（收到：$keep）" ;; esac
  [ "$keep" -ge 1 ] || die '--keep 需要 ≥1'
  local n; n="$(snap_count "$ver")"
  if [ "$n" -le "$keep" ]; then log "快照 $n 份 ≤ 保留 $keep 份，无需清理"; return 0; fi
  while IFS= read -r d; do
    [ -n "$d" ] || continue
    i=$((i+1))
    if [ "$i" -gt "$keep" ]; then
      trash_mv --label "snapshot-$ver-$(basename "$d")" --reason "备份保留策略：--keep $keep" "$d" || warn "挪走失败：$d"
    fi
  done < <(ls -1dt "$(snap_dir_of "$ver")"/*/ 2>/dev/null || true)
  log "保留最新 $keep 份，其余已挪进回收站（rdsh trash ls 可还原）"
}

backup_one() {  # <键> <版本> <源目录> <模式> [标签] [dry|live] → **stdout 只返回快照路径**
  local key="$1" ver="$2" src="$3" mode="$4" label="${5:-}" flag="${6:-live}"
  local dry=0; [ "$flag" = "dry" ] && dry=1
  # 注意：本函数的 **stdout 只用于返回快照路径**（会被 $( ) 捕获），
  # 所有叙述/进度必须走 stderr —— 否则日志会被吞进变量、路径也脏掉（本批踩到）。
  [ -d "$src" ] || { warn "源不存在，跳过：$src" >&2; return 1; }
  local dest_dir dest prev=""
  dest_dir="$(snap_dir_of "$key")"
  dest="$dest_dir/$(backup_stamp)"
  local _k=2                      # 同一秒内连做两次 → 目录名会撞，加序号
  while [ -e "$dest" ]; do dest="$dest_dir/$(backup_stamp)-$_k"; _k=$((_k+1)); done
  [ "$mode" = "snapshot" ] && prev="$(snap_latest "$key")"
  if [ "$dry" = "1" ]; then
    printf '  [dry-run] %s → %s（%s%s）\n' "$src" "$dest" "$mode" "${prev:+，硬链接基准 $(basename "$prev")}" >&2
    return 0
  fi
  local sz_before=0
  sz_before="$(du -sk "$dest_dir" 2>/dev/null | cut -f1 || echo 0)"
  mkdir -p "$dest"
  if [ "$mode" = "snapshot" ]; then
    command -v rsync >/dev/null || { rmdir "$dest" 2>/dev/null || true; die '增量快照需要 rsync（没有它就用默认的全量备份）'; }
    log "快照 $key（版本 $ver）：rsync -a --delete${prev:+ --link-dest=$(basename "$prev")} …" >&2
    local -a args=(-a --delete)
    [ -n "$prev" ] && args+=(--link-dest="$prev")
    if ! rsync "${args[@]}" "$src/" "$dest/"; then
      trash_mv --label "snapshot-failed-$key" --reason 'rsync 失败的半成品' "$dest" || true
      die "rsync 失败，半成品已挪进回收站：$dest"
    fi
  else
    if ! cp -a "$src/." "$dest/"; then
      trash_mv --label "backup-failed-$key" --reason 'cp 失败的半成品' "$dest" || true
      die "cp -a 失败，半成品已挪进回收站：$dest"
    fi
  fi
  snap_write_manifest "$dest" "$key" "$ver" "$src" "$mode" "${prev:-}"
  # 「实际新增」= 版本目录 du 的差（du 在同一次遍历里对硬链接只算一次）——
  # 表观大小 `du -sh $dest` 会把与旧快照共享的硬链接也计入，直接报它会误导。
  local sz_after=0 added=0
  sz_after="$(du -sk "$dest_dir" 2>/dev/null | cut -f1 || echo 0)"
  added=$(( sz_after - ${sz_before:-0} )); [ "$added" -lt 0 ] && added=0
  { printf 'added_kb=%s\n' "$added"; } >> "$dest/MANIFEST.kv"
  # 边界（实测过的坑）：**不要**把快照文件置只读来"防篡改" —— `--link-dest` 的快速校验
  # 比的是"全部保留属性"，快照文件只读(0444)与源(0644)权限不同 → rsync 认为文件变了 →
  # 不再硬链接，增量快照当场退化成全量。篡改由 `--verify`（比 MANIFEST 新的文件）来发现。
  log "快照完成：$dest（$(snap_manifest "$dest" files) 个文件）" >&2
  if [ -n "$prev" ]; then
    log "  实际新增 $(numfmt --to=iec $(( added * 1024 )) 2>/dev/null || printf '%sKB' "$added")；表观 $(du -sh "$dest" 2>/dev/null | cut -f1)（其余与 $(basename "$prev") 共享硬链接）" >&2
  else
    log "  实际占用 $(du -sh "$dest" 2>/dev/null | cut -f1)" >&2
  fi
  printf '%s\n' "$dest"
}

backup_state() {  # [dry|live]：把状态账本快照到本地（不进仓库）；**stdout 只返回快照路径**
  local dry=0; [ "${1:-live}" = "dry" ] && dry=1
  [ -d "$STATE_ROOT" ] || { warn "没有状态账本（$STATE_ROOT）→ 跳过" >&2; return 0; }
  local dest="$STATE_SNAP_ROOT/$(backup_stamp)"
  if [ "$dry" = "1" ]; then printf '  [dry-run] %s → %s（state 只本地备份，不进仓库）\n' "$STATE_ROOT" "$dest" >&2; return 0; fi
  mkdir -p "$dest"
  if ! cp -a "$STATE_ROOT/." "$dest/"; then
    trash_mv --label 'state-snapshot-failed' --reason 'cp 失败的半成品' "$dest" || true
    die "状态账本快照失败，半成品已挪进回收站：$dest"
  fi
  snap_write_manifest "$dest" 'state' 'state' "$STATE_ROOT" 'full' ''
  log "状态账本快照完成：$dest（$(du -sh "$dest" 2>/dev/null | cut -f1)）" >&2
  printf '%s\n' "$dest"
}

backup_list() {  # [<版本>]
  local only="${1:-}"
  log "快照根：$SNAP_ROOT"
  local d ver s
  if [ -d "$SNAP_ROOT" ]; then
    for d in "$SNAP_ROOT"/*/; do
      [ -d "$d" ] || continue
      ver="$(basename "$d")"
      [ -n "$only" ] && [ "$ver" != "$only" ] && continue
      printf '  %-18s %s 份  共 %s%s\n' "$ver" "$(du_count "$d"*/)" "$(du_size "$d")" \
        "$([ "$(snap_manifest "$(ls -1dt "$d"*/ 2>/dev/null | sed -n '1p')" version)" != "$ver" ] && printf '  版本 %s' "$(snap_manifest "$(ls -1dt "$d"*/ 2>/dev/null | sed -n '1p')" version)")"
      while IFS= read -r s; do
        [ -n "$s" ] || continue
        local ak show
        ak="$(snap_manifest "$s" added_kb)"
        if [ -n "$ak" ]; then show="$(numfmt --to=iec $(( ak * 1024 )) 2>/dev/null || printf '%sKB' "$ak") 新增"
        else show="$(snap_manifest "$s" size)"; fi
        printf '      %-18s %-12s %s 个文件  %-9s %s\n' "$(basename "$s")" "$show" \
          "$(snap_manifest "$s" files)" "$(snap_manifest "$s" mode)" \
          "$([ -n "$(snap_manifest "$s" link_dest)" ] && printf '硬链接自 %s（表观 %s）' "$(basename "$(snap_manifest "$s" link_dest)")" "$(snap_manifest "$s" size)")"
      done < <(ls -1dt "$d"*/ 2>/dev/null || true)
    done
  else
    printf '  （还没有任何快照）\n'
  fi
  printf '  %-16s %s 份  共 %s\n' '状态账本' "$(du_count "$STATE_SNAP_ROOT"/*/)" "$(du_size "$STATE_SNAP_ROOT")"
  printf '  旧式全量备份（%s 下）：%s 个目录\n' "$BACKUP_ROOT" "$(du_count "$BACKUP_ROOT"/*/)"
}

cmd_backup() {
  local ver_arg="" mode="full" want_state=0 verify=0 keep="" do_list=0 dry=0 verify_only="" label="" a
  local -a rest=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --snapshot) mode="snapshot" ;;
      --full) mode="full" ;;
      --state) want_state=1 ;;
      --all) ver_arg="__ALL__" ;;
      --verify) verify=1 ;;
      --keep) shift; keep="${1:-}" ;;
      --keep=*) keep="${a#--keep=}" ;;
      --list) do_list=1 ;;
      --label) shift; label="${1:-}" ;;
      --label=*) label="${a#--label=}" ;;
      --dry-run|-n) dry=1 ;;
      -*) die "未知选项：$a（rdsh backup [<目标>|--all] [--snapshot|--full] [--state] [--verify] [--keep N] [--list] [--dry-run]）" ;;
      *) rest+=("$a") ;;
    esac
    shift || true
  done
  if [ "$verify" = "1" ] && [ "${#rest[@]}" -gt 0 ] && [ -f "${rest[0]}/MANIFEST.kv" ]; then
    verify_only="${rest[0]}"          # 兼容：rdsh backup --verify <快照目录>
  fi
  if [ -n "$verify_only" ]; then snap_verify "$verify_only"; return $?; fi
  [ -n "$keep" ] && case "$keep" in ''|*[!0-9]*) die "--keep 需要正整数（收到：$keep）" ;; esac
  [ -n "$ver_arg" ] || ver_arg="${rest[0]:-}"     # 位置参数（版本/序号）也认
  if [ "$do_list" = "1" ]; then backup_list "${rest[0]:-}"; return 0; fi
  [ -n "$ver_arg" ] || [ "$want_state" = "1" ] || die '用法: rdsh backup <目标|--all> [--snapshot] [--state] [--verify] [--keep N] [--dry-run]
       rdsh backup --list [<版本>]
       rdsh backup --verify <快照目录>'

  local failed=0
  if [ "$want_state" = "1" ] || [ "$ver_arg" = "__ALL__" ]; then
    backup_state "$([ "$dry" = "1" ] && echo dry || echo live)" || failed=$((failed+1))
  fi
  if [ "$ver_arg" = "__ALL__" ]; then
    local e ver data snap
    for e in "${ENTRIES[@]:-}"; do
      [ -n "$e" ] || continue
      ver="$(entry_field "$e" 1)"; data="$(entry_field "$e" 4)"
      local ekey; ekey="$(entry_key "$e")"
      [ -d "$data" ] || { warn "$ekey：无数据目录，跳过"; continue; }
      snap="$(backup_one "$ekey" "$ver" "$data" "$mode" "$label" "$([ "$dry" = "1" ] && echo dry || echo live)")" || failed=$((failed+1))
      if [ "$verify" = "1" ] && [ -n "$snap" ] && [ -f "$snap/MANIFEST.kv" ]; then snap_verify "$snap" || failed=$((failed+1)); fi
      if [ -n "$keep" ] && [ "$dry" != "1" ]; then snap_prune "$ekey" "$keep"; fi
    done
  elif [ -n "$ver_arg" ]; then
    local entry; entry="$(resolve_target "$ver_arg")"
    [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理'
    local ver data snap ekey
    ver="$(entry_field "$entry" 1)"; data="$(entry_field "$entry" 4)"
    ekey="$(entry_key "$entry")"
    [ -d "$data" ] || die "版本 $ver 尚无数据目录（$data）"
    snap="$(backup_one "$ekey" "$ver" "$data" "$mode" "$label" "$([ "$dry" = "1" ] && echo dry || echo live)")" || failed=$((failed+1))
    if [ "$verify" = "1" ] && [ -n "$snap" ] && [ -f "$snap/MANIFEST.kv" ]; then snap_verify "$snap" || failed=$((failed+1)); fi
    if [ -n "$keep" ] && [ "$dry" != "1" ]; then snap_prune "$ekey" "$keep"; fi
  fi
  [ "$failed" = "0" ] || { warn "$failed 项未完成"; return 1; }
}

