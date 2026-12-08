#!/bin/bash
# =============================================================================
# rdsh 模组：trash-lib — 回收站原语（带清单、同文件系统、永不 rm）
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=trash-lib
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=回收站原语（带清单、同文件系统、永不 rm）
# rdsh-module: end

# ---------------- 回收站：带索引、默认同文件系统（永不 rm 的落点） ----------------
# 布局：$TRASH_ROOT/<时间戳>-<标签>/{.rdsh-trash.kv, payload...}
#   —— 每一件被"删除"的东西都进一个**带清单的条目目录**：清单里有原路径、体积、原因、
#      跨设备标记与逐项的还原命令；清单写在条目目录里，**不污染被移动的内容**。
#   —— 同一次操作可以带多个来源（如 `debug rm` 的 home + 清单文件）。
#   —— 追加式流水 $TRASH_ROOT/index.log 供人 grep 与 du 统计。
trash_fs_of()    { stat -c '%d' "$1" 2>/dev/null || echo 0; }
trash_same_fs()  { [ "$(trash_fs_of "$1")" = "$(trash_fs_of "$2")" ]; }

trash_mv() {  # [--label 名] [--reason 说明] [--quiet] <路径>...
  local label="" reason="" quiet=0 a
  local -a srcs=()
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --label)  shift; label="${1:-}" ;;
      --reason) shift; reason="${1:-}" ;;
      --quiet|-q) quiet=1 ;;
      --label=*)  label="${a#--label=}" ;;
      --reason=*) reason="${a#--reason=}" ;;
      --)  shift; while [ $# -gt 0 ]; do srcs+=("$1"); shift; done; break ;;
      *) srcs+=("$a") ;;
    esac
    shift || true
  done
  [ "${#srcs[@]}" -gt 0 ] || return 0
  # 只保留真实存在的来源（不存在的静默跳过）
  local -a have=()
  local s
  for s in "${srcs[@]}"; do [ -e "$s" ] || [ -L "$s" ] && have+=("$s"); done
  [ "${#have[@]}" -gt 0 ] || return 0
  [ -n "$label" ] || label="$(basename "${have[0]}")"
  label="$(printf '%s' "$label" | tr -c 'A-Za-z0-9._-' '_')"
  local ts at dest i=2 x dev=0 sz
  ts="$(date +%Y%m%d-%H%M%S)"; at="$(date -Is)"
  mkdir -p "$TRASH_ROOT" 2>/dev/null || { warn "无法创建回收站 $TRASH_ROOT"; return 1; }
  dest="$TRASH_ROOT/$ts-$label"
  while [ -e "$dest" ]; do dest="$TRASH_ROOT/$ts-$label-$i"; i=$((i+1)); done
  trash_same_fs "$(dirname "${have[0]}")" "$TRASH_ROOT" || dev=1
  if [ "$dev" = "1" ] && [ "$quiet" != "1" ]; then
    warn "跨文件系统：${have[0]} → $TRASH_ROOT 会退化为「复制+删除」（慢、且瞬时占用双份空间）"
    warn "  想避免：在 $BASE 下设 TRASH_ROOT（或把 BASE 换到同一文件系统）"
  fi
  if ! mkdir -p "$dest" 2>/dev/null; then warn "无法创建回收条目 $dest"; return 1; fi
  local n=0 total="0" moved=0 items=""
  TRASH_LAST_DEST=""; TRASH_LAST_ITEMS=()
  for x in "${have[@]}"; do
    local bn tgt; bn="$(basename "$x")"; tgt="$dest/$bn"; i=2
    while [ -e "$tgt" ]; do tgt="$dest/$bn-$i"; i=$((i+1)); done
    if mv "$x" "$tgt" 2>/dev/null; then
      n=$((n+1)); sz="$(du -sh "$tgt" 2>/dev/null | cut -f1 || true)"
      items="${items}orig.$n=$x
dest.$n=$tgt
size.$n=${sz:-?}
restore.$n=mv $tgt $x
"
      TRASH_LAST_ITEMS+=("$tgt")
      moved=1
    else
      warn "无法移动：$x（权限？）→ 请手动处理"
    fi
  done
  if [ "$moved" = "0" ]; then
    rmdir "$dest" 2>/dev/null || true
    warn '没有任何条目被移动'
    return 1
  fi
  total="$(du -sh "$dest" 2>/dev/null | cut -f1 || echo '?')"
  ( umask 077
    { printf 'version=1\nat=%s\nlabel=%s\nreason=%s\ncount=%s\ntotal=%s\ncross_device=%s\n' \
        "$at" "$label" "${reason:-—}" "$n" "$total" "$dev"
      printf '%s' "$items"
    } > "$dest/.rdsh-trash.kv"
    printf '%s|%s|%s|%s|%s|%s\n' "$at" "$(basename "$dest")" "$label" "$total" "${reason:-—}" "$dev" >> "$TRASH_INDEX"
  )
  TRASH_LAST_DEST="$dest"      # 供 restore --merge 之类复用"刚被挪走的那一份"
  if [ "$quiet" != "1" ]; then
    warn "已移到回收站：$dest"
    warn "  还原：rdsh trash restore $(basename "$dest")    体积：$total"
  fi
  return 0
}
rdsh_trash()       { trash_mv --reason "${2:-清理}" "$1"; }
rdsh_trash_quiet() { trash_mv --quiet --reason "${2:-清理}" "$1"; }

