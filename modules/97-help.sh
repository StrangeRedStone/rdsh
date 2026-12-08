#!/bin/bash
# =============================================================================
# rdsh 模组：help — 帮助由清单生成，不再手写第二份命令表
# =============================================================================
# rdsh-module: id=help
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=帮助：按模组/命令列出能力（内容来自各模组清单）
# rdsh-module: end

help_bridge_row() {  # <命令或子命令> → 契约行（无则空）
  bridge_spec_rows 2>/dev/null | awk -F'|' -v t="$1" '
    NF>=6 && ($2==t || index($2,t" ")==1) { print; exit }'
}

help_commands_of_module() {  # <模组id> → 排序后的命令名
  local mid="$1" c
  for c in "${!RD_CMD_MODULE[@]}"; do
    [ "${RD_CMD_MODULE[$c]}" = "$mid" ] && printf '%s\n' "$c"
  done | sort
}

cmd_help() {
  local topic="${1:-}"
  if [ -n "$topic" ]; then
    # 1) 命令
    if [ -n "${RD_CMD_HANDLER[$topic]:-}" ]; then
      local mid="${RD_CMD_MODULE[$topic]}"
      printf 'rdsh %s — %s\n' "$topic" "${RD_MOD_SUMMARY[$mid]:-}"
      printf '  模组：%s（%s v%s，iface %s）\n' "$mid" "${RD_MOD_KIND[$mid]:-}" \
        "${RD_MOD_VERSION[$mid]:-?}" "${RD_MOD_IFACE[$mid]:-?}"
      local row; row="$(help_bridge_row "$topic")"
      [ -n "$row" ] && printf '  契约：%s\n' "$row"
      if declare -F "usage_$topic" >/dev/null 2>&1; then "usage_$topic"; fi
      return 0
    fi
    # 2) 模组
    if [ -n "${RD_MOD_FILE[$topic]:-}" ]; then
      printf '模组 %s — %s\n' "$topic" "${RD_MOD_SUMMARY[$topic]}"
      printf '  版本 %s / iface %s / kind %s\n' "${RD_MOD_VERSION[$topic]}" "${RD_MOD_IFACE[$topic]}" "${RD_MOD_KIND[$topic]}"
      printf '  命令：\n'; help_commands_of_module "$topic" | sed 's/^/    rdsh /'
      [ -n "${RD_MOD_DSH[$topic]:-}" ] && printf '  DSH 兼容范围：%s\n' "${RD_MOD_DSH[$topic]}"
      return 0
    fi
    # 3) 契约里的子命令（如 wake add / state rebind）
    local row2; row2="$(help_bridge_row "$topic")"
    [ -n "$row2" ] && { printf 'rdsh %s\n' "$row2"; return 0; }
    die "没有这个命令或模组：$topic（rdsh help 看总览）"
  fi

  printf 'rdsh %s — 模块化加载器（模块 iface %s，外部能力 iface %s）\n' \
    "$RDSH_VERSION" "$RDSH_MODULE_IFACE" "$RDSH_EXEC_IFACE"
  printf '  BASE=%s\n  MANAGE_ROOT=%s\n  模组目录=%s\n' "$BASE" "$MANAGE_ROOT" "$RDSH_MODULE_DIR"
  printf '\n命令（按模组）：\n'
  local mid c
  for mid in "${RD_MOD_ORDER[@]}"; do
    [ "${RD_MOD_KIND[$mid]}" = "shell" ] || continue
    local -a cs=()
    while IFS= read -r c; do [ -n "$c" ] && cs+=("$c"); done < <(help_commands_of_module "$mid")
    [ "${#cs[@]}" -gt 0 ] || continue
    printf '\n  [%s] %s\n' "$mid" "${RD_MOD_SUMMARY[$mid]}"
    for c in "${cs[@]}"; do
      printf '    rdsh %-22s\n' "$c"
    done
  done

  # 外部模组（exec，已安装）
  local has_exec=0
  for mid in "${RD_MOD_ORDER[@]}"; do
    [ "${RD_MOD_KIND[$mid]}" = "exec" ] || continue
    has_exec=1
    printf '\n  [%s] %s（外部模组 v%s）\n' "$mid" "${RD_MOD_SUMMARY[$mid]}" "${RD_MOD_VERSION[$mid]}"
    help_commands_of_module "$mid" | sed 's/^/    rdsh /'
  done

  # 旧版 plugins.d（仍兼容）
  local prows; prows="$(plugin_rows 2>/dev/null || true)"
  if [ -n "$prows" ]; then
    printf '\n  [plugins.d] 旧版外部能力（仍兼容）\n'
    while IFS='|' read -r _id sc _args _risk _def summary; do
      [ -n "$_id" ] || continue
      printf '    rdsh %-22s %s\n' "$sc" "$summary"
    done <<< "$prows"
  fi

  # 契约里的多词子命令（帮助里要能被点到）
  printf '\n常用子命令：\n'
  bridge_spec_rows 2>/dev/null | awk -F'|' 'NF>=6 && $2 ~ / / {printf "    rdsh %-32s %s\n",$2,$6}'
  cat <<'TOPICS'
    rdsh state rebind <旧路径|键> <新路径>   改名/移动后重绑账本身份
    rdsh state rename <目标> [<新目录名>]   目录名规范化（mv+账本+.map 一次改齐）
    rdsh state role <目标> <角色>           改角色（current|baseline|retire-candidate|retired）
    rdsh module index [--refresh]           列网络模组索引
    rdsh module install <id>[@版本]         安装外部模组（默认只出计划）
    rdsh compat [--json]                    兼容性矩阵
TOPICS
  printf '\n  rdsh <命令> --help / rdsh help <命令|模组> 看单个条目；完整文档见仓库 docs/。\n'
}
