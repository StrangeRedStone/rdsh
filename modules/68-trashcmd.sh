#!/bin/bash
# =============================================================================
# rdsh 模组：trash — 回收站查看与还原
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=trash
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=回收站查看与还原
# rdsh-module: command=trash|trashcan:cmd_trash
# rdsh-module: end

# ---------------- trash：回收站的查看与还原 ----------------
cmd_trash() {
  local sub="ls"
  if [ $# -gt 0 ]; then sub="$1"; shift; fi
  case "$sub" in
    # 注意：不要写 `[ $# -gt 0 ] && shift` —— 无参数时它返回 1，set -e 会直接退出
    ls|list) log "回收站：$TRASH_ROOT（流水：$TRASH_INDEX）"; du_report_trash ;;
    restore)
      local sel="${1:-}" force=0 dry=0 a2
      for a2 in "$@"; do
        case "$a2" in --force) force=1 ;; --dry-run|-n) dry=1 ;; esac
      done
      [ -n "$sel" ] || die '用法: rdsh trash restore <条目名|--last> [--force] [--dry-run]'
      [ -d "$TRASH_ROOT" ] || die "没有回收站（$TRASH_ROOT）"
      local entry=""
      if [ "$sel" = "--last" ]; then
        entry="$(ls -1dt "$TRASH_ROOT"/*/ 2>/dev/null | sed -n '1p' || true)"
      else
        case "$sel" in "$TRASH_ROOT"/*) entry="$sel" ;; *) entry="$TRASH_ROOT/$sel" ;; esac
      fi
      [ -d "$entry" ] || die "找不到回收条目：$sel（rdsh trash ls 看全部）"
      local mf="$entry/.rdsh-trash.kv"
      [ -f "$mf" ] || die "该条目没有清单（$mf）—— 不是 rdsh 建的条目，请手工处理"
      log "还原条目：$(basename "$entry")$([ "$dry" = "1" ] && printf '（--dry-run：只出计划，不动任何文件）')"
      local i=1 orig dest moved=0 skipped=0
      while :; do
        orig="$(sed -nE "s/^orig\\.$i=(.*)$/\\1/p" "$mf" | tail -1)"
        dest="$(sed -nE "s/^dest\\.$i=(.*)$/\\1/p" "$mf" | tail -1)"
        [ -n "$orig" ] || break
        # 注意用 -e **或 -L**：软链（尤其断链）的 -e 为假 —— 退役场景里被收走的正是这种链
        if { [ -e "$orig" ] || [ -L "$orig" ]; } && [ "$force" != "1" ]; then
          warn "目标已存在，跳过（不覆盖；要覆盖加 --force）：$orig"; skipped=$((skipped+1)); i=$((i+1)); continue
        fi
        if [ -e "$dest" ] || [ -L "$dest" ]; then
          mkdir -p "$(dirname "$orig")"
          if [ "$force" = "1" ] && { [ -e "$orig" ] || [ -L "$orig" ]; }; then rdsh_trash_quiet "$orig"; fi
          if [ "$dry" = "1" ]; then
            log "  [dry-run] 将还原：$orig（来自 $(basename "$dest")）"; moved=$((moved+1))
          elif mv "$dest" "$orig"; then
            log "  已还原：$orig"; moved=$((moved+1))
          else
            warn "  还原失败：$orig"
          fi
        fi
        i=$((i+1))
      done
      # 只有真还原才写留痕；--dry-run **绝不能改清单**（踩过：干跑往里追加了 3 行 restored_at）
      [ "$dry" != "1" ] && ( umask 077; printf 'restored_at=%s\n' "$(date -Is)" >> "$mf" )
      if [ "$dry" = "1" ]; then
        log "计划还原 $moved 项（--dry-run：**未动任何文件**）$([ "$skipped" -gt 0 ] && printf '，将跳过 %s 项' "$skipped")"
      else
        log "还原完成：$moved 项$([ "$skipped" -gt 0 ] && printf '，跳过 %s 项' "$skipped")"
      fi
      log '（条目目录保留作痕迹；rdsh du --purge trash 可清理）'
      ;;
    -h|--help|help)
      cat <<'USAGE'
rdsh trash —— 回收站（"永不 rm" 的落点）

用法:
  rdsh trash ls                            列出条目（时间 / 标签 / 体积 / 原因 / 原路径 / 是否已还原）
  rdsh trash restore <条目名|--last> [--force]
                                           按清单逐项还原；目标已存在则跳过（不覆盖），--force 才腾位

布局: $TRASH_ROOT/<时间戳>-<标签>/{.rdsh-trash.kv, <被移动的东西>}
      清单含 orig.N / dest.N / size.N / restore.N 与跨设备标记；真删走 rdsh du --purge trash
USAGE
      ;;
    *) die '用法: rdsh trash [ls|restore <条目名|--last> [--force]]' ;;
  esac
}

