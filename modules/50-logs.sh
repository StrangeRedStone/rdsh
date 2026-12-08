#!/bin/bash
# =============================================================================
# rdsh 模组：logs — 启动日志查看/清理
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=logs
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=启动日志查看/清理
# rdsh-module: command=logs|log:cmd_logs
# rdsh-module: end

# ---------------- logs：查看/清理启动日志 ----------------
cmd_logs() {
  local follow=0 open=0 clean=0 target="" a
  for a in "$@"; do case "$a" in -f|--follow) follow=1 ;; -o|--open) open=1 ;; --clean) clean=1 ;; *) target="$a" ;; esac; done
  [ -d "$LOG_DIR" ] || die "日志目录不存在：$LOG_DIR（还没用 rdsh 启动过？）"

  if [ "$clean" = "1" ]; then
    local f n=0
    for f in "$LOG_DIR"/web-*.log; do
      [ -f "$f" ] || continue
      : > "$f"; n=$((n+1))
    done
    log "已清空 $n 个日志文件（文件保留，内容清掉）"
    return 0
  fi

  local ver=""
  if [ -z "$target" ]; then
    ver=$(entry_field "$(pick_default)" 1)
  else
    local entry; entry=$(resolve_target "$target")
    [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理'
    ver=$(entry_field "$entry" 1)
  fi
  # 日志名带端口（同版本多实例各写各的）：优先"该版本正在跑的实例端口"，
  # 再回退默认端口，再回退旧命名 web-<版本>.log，最后回退任意端口的最新一份
  local f="" cand p rp="" _pid _ver _dir _data _kind _id _unit _st
  while IFS='|' read -r p _pid _ver _dir _data _kind _id _unit _st; do
    [ -n "$p" ] || continue
    [ "$_ver" = "$ver" ] && { rp="$p"; break; }
  done <<< "$(instances_live)"
  for cand in ${rp:+"$LOG_DIR/web-$ver-$rp.log"} "$LOG_DIR/web-$ver-$WEB_PORT.log" "$LOG_DIR/web-$ver.log"; do
    [ -f "$cand" ] && { f="$cand"; break; }
  done
  if [ -z "$f" ]; then
    f="$(ls -1t "$LOG_DIR"/web-"$ver"-*.log 2>/dev/null | head -1 || true)"
  fi
  [ -n "$f" ] || die "没有 $ver 的启动日志（该版本还没启动过？用 rdsh logs --clean 清理全部）"

  echo "日志文件（token 已打码显示）：$f"
  ls -la "$LOG_DIR" | sed 's/^/  /'
  if [ "$open" = "1" ] && command -v xdg-open >/dev/null; then xdg-open "$f"; return 0; fi
  echo '--- 末尾 200 行 ---'
  if [ "$follow" = "1" ]; then
    tail -f "$f"
  else
    sed -E 's/token=[A-Za-z0-9_-]+/token=***/g' "$f" | tail -200
  fi
}

