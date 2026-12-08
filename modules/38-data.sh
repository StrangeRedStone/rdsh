#!/bin/bash
# =============================================================================
# rdsh 模组：data — 查看/打开某版本的数据目录
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=data
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=查看/打开某版本的数据目录
# rdsh-module: command=data:cmd_data
# rdsh-module: end

cmd_data() {
  [ $# -ge 1 ] || die "用法: rdsh data [-o] <序号|版本名|项目名|检出路径>"
  local open=0 args=() a
  for a in "$@"; do case "$a" in -o|--open ) open=1 ;; * ) args+=("$a") ;; esac; done
  local entry; entry=$(resolve_target "${args[0]}") || die '解析目标失败'
  [[ "$entry" == UNMANAGED:* ]] && die '该检出未纳入管理，先运行: rdsh add <路径> --mode iso|link|body'
  local ver data
  ver=$(entry_field "$entry" 1); data=$(entry_field "$entry" 4)
  echo "版本 $ver 的数据目录: $data"
  if [ "$data" = "$LEGACY_HOME" ] && [ ! -d "$data" ]; then
    die "目标 $data 不存在，先确认 ~/.dsh 位置或改 .map"
  fi
  [ -d "$data" ] || { log "创建 $data"; mkdir -p "$data"; chmod 700 "$data"; }
  if [ "$open" = "1" ]; then
    command -v xdg-open >/dev/null && xdg-open "$data" || echo "请手动打开: $data"
  fi
}

