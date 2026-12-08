#!/bin/bash
# =============================================================================
# rdsh 模组：restore — 从快照/克隆/远端恢复
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=restore
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=从快照/克隆/远端恢复
# rdsh-module: command=restore:cmd_restore
# rdsh-module: end

# ---------------- restore：从本地快照 / 本地克隆 / 远端仓库 恢复 ----------------
# 三类来源，语义不同（分开对待，不做"全部下载"）：
#   ① 本地快照 —— $BACKUP_ROOT/snapshots|state-snapshots（数据 home / 状态账本）。
#                 **会话数据只认这一条路**（隐私裁定），远端一律拒绝
#   ② 本地克隆 —— 「我的 dsh」仓库的本地克隆（插件/补丁/稳定根/预设/配置）
#   ③ 远端仓库 —— git URL（clone 到本地再按 ② 处置；不接受 --type data/state）
# 安全：
#   * 覆盖前把既有目标整体挪进回收站（带清单 → 一步还原）
#   * 凭据 .credentials.yaml **默认不恢复**（要显式 --with-creds）
#   * 记忆三库（lessons/facts/backlog）默认**按条目追加**（append-only 语义），不整文件覆盖
#   * 没有 --yes 只预览；收尾自动调 doctor
RESTORE_TYPES="data state plugins patches shared presets config"
MD_LIBS="lessons.md facts.md backlog.md"
DOCTOR_AFTER=1

restore_type_src() {  # <类型> → 该类型在源里的相对路径
  case "$1" in
    data|state) printf '' ;;
    plugins) printf 'plugins' ;;
    patches) printf 'patches' ;;
    shared)  printf 'shared' ;;
    presets) printf 'shared/presets' ;;
    config)  printf 'config/rdsh.config' ;;
  esac
}
restore_type_dst() {  # <类型> <版本> → 本机目标路径
  case "$1" in
    data)    printf '%s/%s' "$DATA_ROOT" "${2:?data 需要版本号}" ;;
    state)   printf '%s' "$STATE_ROOT" ;;
    plugins) printf '%s' "$PLUGIN_ROOT" ;;
    patches) printf '%s' "$PATCHES_ROOT" ;;
    shared)  printf '%s' "$SHARED_ROOT" ;;
    presets) printf '%s/.agent-presets' "$SHARED_ROOT" ;;
    config)  printf '%s' "$RDSH_CONFIG" ;;
  esac
}
restore_type_kind() { case "$1" in config) printf 'file' ;; *) printf 'dir' ;; esac; }

md_headings()  { [ -f "$1" ] && grep '^## ' "$1" 2>/dev/null || true; }
md_new_count() { comm -23 <(md_headings "$1" | sort -u) <(md_headings "$2" | sort -u) 2>/dev/null | grep -c . || true; }
md_merge_append() {  # <源> <目标>：把源里目标没有的 ## 块**追加**到目标
  local src="$1" dst="$2" n extra
  [ -f "$src" ] || return 1
  if [ ! -f "$dst" ]; then cp -p "$src" "$dst"; return 0; fi
  n="$(md_new_count "$src" "$dst")"
  if [ "${n:-0}" = "0" ]; then log "  = $(basename "$dst")：没有新条目"; return 0; fi
  extra="$(awk -v dstfile="$dst" '
    BEGIN { while ((getline line < dstfile) > 0) have[line]=1 }
    /^## / { if (!($0 in have)) { keep=1; nb++; buf[nb]=$0 } else { keep=0 } ; next }
    { if (keep) buf[nb] = buf[nb] "\n" $0 }
    END { for (i=1;i<=nb;i++) print buf[i] }
  ' "$src")"
  { printf '\n'; printf '%s\n' "$extra"; } >> "$dst"
  log "  + $(basename "$dst")：追加了 $n 条"
}

restore_resolve_ver() {  # <版本片段|键> → 快照/账本里的确切**对象键**
  # 同版本多份时用 -2/-3 次号点名；片段命中多份就报错（不替用户选）
  local want="$1" e k hit="" n=0
  [ -n "$want" ] || return 0
  if [ "${#ENTRIES[@]}" -gt 0 ]; then
    e="$(resolve_target "$want" 2>/dev/null || true)"
    case "$e" in UNMANAGED:*|"") ;; *) entry_key "$e"; return 0 ;; esac
  fi
  local -a cands=()
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    case "$k" in "$want") cands+=("$k") ;; esac
  done < <(state_keys)
  [ "${#cands[@]}" = "1" ] && { printf '%s' "${cands[0]}"; return 0; }
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    case "$k" in *"$want"*) hit="$k"; n=$((n+1)) ;; esac
  done < <(state_keys)
  if [ "$n" -gt 1 ]; then
    warn "“$want” 命中 $n 个对象（同版本多份？）：$(state_keys | tr '\n' ' ')" >&2
    return 1
  fi
  [ "$n" = "1" ] && { printf '%s' "$hit"; return 0; }
  printf '%s' "$want"
}

usage_restore() {
  cat <<'USAGE'
rdsh restore —— 从本地快照 / 本地克隆 / 远端仓库 恢复

用法:
  rdsh restore --list
  rdsh restore --type <类> [--from <源>] [--file <相对路径>] [选项]

资产类型:
  data      某版本的数据 home（含会话/存储）——**只从本地快照恢复**，远端一律拒绝
  state     状态账本（只本地快照；账本不进任何仓库）
  plugins / patches / shared / presets / config

来源 --from:
  <本地目录>   rdsh 快照目录（含 MANIFEST.kv）或「我的 dsh」本地克隆
  git:<URL>    远端仓库（clone 到本地再恢复；不接受 data/state）
  省略         data/state 取本地最新快照；其余取 $RDSH_MYDSH_REPO

选项:
  --diff           只显示差异（rsync --dry-run / 记忆三库条目差）
  --merge          记忆三库按条目**追加**，不整文件覆盖（shared/data 可用）
  --with-creds     data 恢复时连 .credentials.yaml 一起（默认跳过）
  --dry-run        只预览
  --yes, -y        真正写入（既有目标先整体挪进回收站，可一步还原）
  --no-doctor      收尾不调 doctor
USAGE
}

cmd_restore_list() {
  log '可用来源'
  echo
  printf '  本地快照（数据 home）：%s\n' "$SNAP_ROOT"
  local d
  for d in "$SNAP_ROOT"/*/; do
    [ -d "$d" ] || continue
    printf '    %-16s %s 份  最新 %s\n' "$(basename "$d")" "$(du_count "$d"*/)" \
      "$(basename "$(ls -1dt "$d"*/ 2>/dev/null | sed -n '1p' || true)")"
  done
  [ -d "$SNAP_ROOT" ] || printf '    （还没有快照 → rdsh backup --all --state --snapshot）\n'
  printf '  状态账本快照：%s（%s 份）\n' "$STATE_SNAP_ROOT" "$(du_count "$STATE_SNAP_ROOT"/*/)"
  printf '  回收站：%s（%s 个条目；rdsh trash restore 可整份还原）\n' "$TRASH_ROOT" "$(du_count "$TRASH_ROOT"/*/)"
  if [ -n "$MYDSH_REPO" ]; then
    printf '  「我的 dsh」本地克隆（MYDSH_REPO）：%s%s\n' "$MYDSH_REPO" "$([ -d "$MYDSH_REPO" ] || printf '  ⚠️ 不存在')"
  else
    printf '  「我的 dsh」本地克隆：未配置（设 MYDSH_REPO 或 --from <目录>）\n'
  fi
  printf '  远端：--from git:<URL>（plugins/patches/shared/presets/config；data/state 不接受）\n'
}

cmd_restore() {
  local from="" type="" file="" ver="" diff_only=0 merge=0 creds=0 dry=0 yes=0 a
  local -a rest=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --list) cmd_restore_list; return 0 ;;
      --from) shift; from="${1:-}" ;;
      --from=*) from="${a#--from=}" ;;
      --type) shift; type="${1:-}" ;;
      --type=*) type="${a#--type=}" ;;
      --file) shift; file="${1:-}" ;;
      --file=*) file="${a#--file=}" ;;
      --diff) diff_only=1 ;;
      --merge) merge=1 ;;
      --with-creds) creds=1 ;;
      --dry-run|-n) dry=1 ;;
      --yes|-y) yes=1 ;;
      --no-doctor) DOCTOR_AFTER=0 ;;
      -h|--help|help) usage_restore; return 0 ;;
      -*) die "未知选项：$a（rdsh restore --list / --help 看用法）" ;;
      *) rest+=("$a") ;;
    esac
    shift || true
  done
  # 位置参数归属：没给 --type 时第一个位置参数是类型，给了则是版本
  if [ -z "$type" ]; then type="${rest[0]:-}"; [ -n "$ver" ] || ver="${rest[1]:-}"
  else [ -n "$ver" ] || ver="${rest[0]:-}"; fi
  [ -n "$type" ] || { usage_restore; return 1; }
  case " $RESTORE_TYPES " in *" $type "*) ;; *) die "未知资产类型：$type（可选：$RESTORE_TYPES）" ;; esac

  local src_kind=""
  if [ -n "$from" ]; then
    case "$from" in
      git:*|http://*|https://*|git@*|ssh://*) src_kind="git" ;;
      *) src_kind="local" ;;
    esac
  else
    case "$type" in
      data|state) src_kind="local" ;;
      *) if [ -n "$MYDSH_REPO" ]; then src_kind="local"; from="$MYDSH_REPO"
         else die '没给 --from，也没配置 MYDSH_REPO（「我的 dsh」本地克隆路径）'; fi ;;
    esac
  fi
  if [ "$src_kind" = "git" ]; then
    case "$type" in
      data|state) die "拒绝：$type 是会话/本机状态数据，**只从本地源恢复**（隐私裁定）。远端只用于 plugins/patches/shared/presets/config" ;;
    esac
    local url="${from#git:}" dest="$BACKUP_ROOT/restore-src-$(backup_stamp)"
    if [ "$dry" = "1" ]; then
      printf '  [dry-run] git clone --depth 1 %s %s\n' "$url" "$dest"; return 0
    fi
    log "克隆远端仓库 → $dest"
    git clone --depth 1 "$url" "$dest" >/dev/null 2>&1 || die "clone 失败：$url"
    from="$dest"
    log '已克隆到本地（保留备查）：'"$from"
  fi
  if [ -z "$from" ]; then
    case "$type" in
      state) from="$(ls -1dt "$STATE_SNAP_ROOT"/*/ 2>/dev/null | sed -n '1p' || true)" ;;
      data)
        local vkey; vkey="$(restore_resolve_ver "$ver")"
        [ -n "$vkey" ] || die 'data 恢复要指明版本：rdsh restore --type data <版本片段>'
        from="$(ls -1dt "$(snap_dir_of "$vkey")"/*/ 2>/dev/null | sed -n '1p' || true)"
        [ -n "$from" ] && ver="$vkey" ;;
    esac
    [ -n "$from" ] || die "本地快照里找不到可用的 $type 源（先 rdsh backup）"
    log "未指定 --from，用最新本地快照：$from"
  fi
  [ -d "$from" ] || die "源目录不存在：$from"
  local src_is_snap=0
  if [ -f "$from/MANIFEST.kv" ]; then
    src_is_snap=1
    local mver mkey; mver="$(snap_manifest "$from" version)"; mkey="$(snap_manifest "$from" key)"
    if [ "$mver" = "state" ]; then
      [ "$type" = "state" ] || die "该快照是状态账本快照（version=state）→ 用 --type state"
    else
      case "$type" in
        data|state)
          # **用快照里的对象键**定位数据 home：同版本多份（-2/-3）时这才分得开
          [ -n "$ver" ] || ver="${mkey:-$mver}"
          ;;
        *) die "该快照是数据 home 快照（键 ${mkey:-$mver}）→ 用 --type data" ;;
      esac
    fi
  else
    case "$type" in
      data|state) die "该目录不是 rdsh 快照（没有 MANIFEST.kv）：$from" ;;
      *) [ -d "$from/plugins" ] || [ -d "$from/shared" ] || warn "源里既没有 plugins/ 也没有 shared/，可能不是「我的 dsh」克隆：$from" ;;
    esac
  fi

  local rel src dst
  rel="$(restore_type_src "$type")"
  if [ "$type" = "state" ]; then dst="$(restore_type_dst state '')"; else dst="$(restore_type_dst "$type" "$ver")"; fi
  case "$type" in data|state) src="$from" ;; *) src="$from/${rel}" ;; esac
  if [ -n "$file" ]; then
    src="$src/$file"
    [ "$(restore_type_kind "$type")" = "dir" ] && dst="$dst/$file"
  fi
  [ -e "$src" ] || die "源里没有这一项：$src"

  log "恢复：$type（源=$([ "$src_kind" = git ] && printf '远端克隆' || printf '本地')）"
  printf '  源  ：%s\n  目标：%s%s\n' "$src" "$dst" "$([ -e "$dst" ] && printf '（已存在 → 先整体挪进回收站）' || printf '（新建）')"
  if [ "$type" = "data" ]; then
    printf '  说明：含会话/存储；凭据 .credentials.yaml %s；恢复后请重启该版本实例\n' \
      "$([ "$creds" = "1" ] && printf '一并恢复（--with-creds）' || printf '默认跳过（要它加 --with-creds）')"
  fi

  local kind; kind="$(restore_type_kind "$type")"
  if [ "$diff_only" = "1" ]; then
    log '--diff：只看差异'
    if [ "$kind" = "file" ]; then
      diff -u "$dst" "$src" 2>/dev/null | head -40 || printf '  （目标不存在或无法比较）\n'
    else
      local nd=""
      command -v rsync >/dev/null && nd="$(rsync -ain --delete "$src/" "$dst/" 2>/dev/null | grep -c '^[<>]' || true)"
      printf '  与目标比：%s 处差异\n' "${nd:-（无 rsync，跳过目录比较）}"
      local lib
      for lib in $MD_LIBS; do
        [ -f "$src/$lib" ] && printf '    %-14s 源里有 %s 条目标没有\n' "$lib" "$(md_new_count "$src/$lib" "$dst/$lib")"
      done
    fi
    return 0
  fi
  if [ "$dry" = "1" ] || [ "$yes" != "1" ]; then
    log "$([ "$dry" = "1" ] && printf -- '--dry-run' || printf '预览模式（没有 --yes）')：没有写入任何东西"
    [ "$merge" = "1" ] && log "（--merge：$MD_LIBS 按条目追加，不整文件覆盖）"
    return 0
  fi

  if [ "$merge" = "1" ] && { [ "$type" = "shared" ] || [ "$type" = "data" ]; }; then
    trash_mv --label "restore-$type" --reason "restore --merge 前的既有内容" "$dst" || warn '挪走既有内容失败'
    local oldroot="${TRASH_LAST_ITEMS[0]:-}"
    mkdir -p "$dst"
    if [ "$type" = "shared" ]; then rsync -a "$src/" "$dst/"; else cp -a "$src/." "$dst/"; fi
    local lib
    for lib in $MD_LIBS; do
      [ -f "$src/$lib" ] || continue
      if [ -n "$oldroot" ] && [ -f "$oldroot/$lib" ]; then
        cp -p "$oldroot/$lib" "$dst/$lib.old-copy"
        md_merge_append "$src/$lib" "$dst/$lib.old-copy" >/dev/null 2>&1 || true
        cp -p "$dst/$lib.old-copy" "$dst/$lib"
      fi
      md_merge_append "$src/$lib" "$dst/$lib"
    done
    log "合并完成；旧内容在回收站：${oldroot:-（未挪）}（rdsh trash restore 可整份还原）"
  else
    if [ -e "$dst" ]; then
      trash_mv --label "restore-$type" --reason "restore $type 覆盖前的既有内容" "$dst" || warn '挪走既有内容失败'
    fi
    if [ "$kind" = "file" ]; then
      mkdir -p "$(dirname "$dst")"; cp -p "$src" "$dst"
    elif [ "$type" = "data" ]; then
      mkdir -p "$dst"
      # MANIFEST.kv 是快照的元数据，不属于数据 home，不能复制进去
      local -a ex=(--exclude=MANIFEST.kv)
      [ "$creds" = "1" ] || ex+=(--exclude=.credentials.yaml)
      # 快照是**只读**的（防就地改动连带改坏更早的快照）；恢复出来的东西必须可写，
      # 否则 dsh 连自己的数据 home 都写不了 —— 用 --chmod 给目录/文件补 u+w
      [ "$src_is_snap" = "1" ] && ex+=(--chmod=Du+w,Fu+w)
      rsync -a "${ex[@]}" "$src/" "$dst/" || die 'rsync 失败'
      chmod 700 "$dst" 2>/dev/null || true
    else
      mkdir -p "$dst"
      local -a ex2=()
      if [ "$src_is_snap" = "1" ]; then ex2+=(--exclude=MANIFEST.kv --chmod=Du+w,Fu+w); fi
      rsync -a "${ex2[@]}" "$src/" "$dst/" || die 'rsync 失败'
    fi
    log "已恢复 $type → $dst"
  fi

  if [ "${DOCTOR_AFTER:-1}" = "1" ] && [ -f "$MANAGE_ROOT/doctor.sh" ]; then
    echo
    log '收尾验证（doctor --quiet）：'
    bash "$MANAGE_ROOT/doctor.sh" --quiet 2>&1 | tail -6 || warn 'doctor 未通过或无输出 → 手工跑 rdsh doctor'
  else
    log '收尾：跑一次 rdsh doctor（断链/账本/插件一致性）'
  fi
  [ "$type" = "data" ] && warn '数据 home 已恢复 → 重启该版本实例后生效'
  return 0
}

