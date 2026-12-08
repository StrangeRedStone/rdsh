#!/bin/bash
# =============================================================================
# rdsh 模组：selfcheck — 清单/处理器/契约的一致性自检
# =============================================================================
# rdsh-module: id=selfcheck
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=三份清单一致性自检（模组清单 / 处理器 / 门面契约）
# rdsh-module: command=selfcheck|check:cmd_selfcheck
# rdsh-module: end

cmd_selfcheck() {
  local err=0 n_builtin=0 n_exec=0 n_cmd=0 c h mid
  for mid in "${RD_MOD_ORDER[@]}"; do
    case "${RD_MOD_KIND[$mid]}" in shell) n_builtin=$((n_builtin+1)) ;; exec) n_exec=$((n_exec+1)) ;; esac
  done
  for c in "${!RD_CMD_HANDLER[@]}"; do n_cmd=$((n_cmd+1)); done

  printf '[selfcheck] 模组：%s（内置 %s / 外部 %s）；命令 %s；契约 %s 条\n' \
    "${#RD_MOD_ORDER[@]}" "$n_builtin" "$n_exec" "$n_cmd" \
    "$(bridge_spec_rows 2>/dev/null | grep -c '|' || true)"

  # 1) 每个命令的处理器必须存在
  for c in "${!RD_CMD_HANDLER[@]}"; do
    h="${RD_CMD_HANDLER[$c]}"; mid="${RD_CMD_MODULE[$c]}"
    case "$h" in
      @exec:*)
        local bin="${h#@exec:}"
        [ -x "$bin" ] || { printf '[selfcheck] [error] %s → 外部模组可执行缺失：%s\n' "$c" "$bin"; err=1; }
        ;;
      \!*)
        [ -f "$MANAGE_ROOT/${h#!}" ] || { printf '[selfcheck] [error] %s → 转发目标不存在：%s\n' "$c" "${h#!}"; err=1; }
        ;;
      *)
        declare -F "$h" >/dev/null 2>&1 || { printf '[selfcheck] [error] %s → 处理器未定义：%s（模组 %s）\n' "$c" "$h" "$mid"; err=1; }
        ;;
    esac
  done

  # 2) 契约首词必须可派发（内置 / 外部 / 旧 plugins.d）
  local spec_list ext_list
  spec_list="$(bridge_spec_rows 2>/dev/null | awk -F'|' 'NF>=6{print $2}' | awk '{print $1}' | grep . | sort -u || true)"
  ext_list="$(plugin_rows 2>/dev/null | awk -F'|' '{print $2}' | awk '{print $1}' | grep . | sort -u || true)"
  local x bad=0
  for x in $spec_list; do
    if [ -n "${RD_CMD_HANDLER[$x]:-}" ] || printf '%s\n' "$ext_list" | grep -qx "$x"; then :; else
      printf '[selfcheck] [error] 契约里有、派发里没有：%s\n' "$x"; err=1; bad=1
    fi
  done

  # 3) 旧版 plugins.d 的接口版本
  local n_plugin; n_plugin="$(plugin_files | grep -c . || true)"
  printf '[selfcheck] [info] 旧版外部能力目录 %s（%s 个可执行文件）\n' "$RDSH_PLUGINS_DIR" "${n_plugin:-0}"
  if [ "${n_plugin:-0}" -gt 0 ]; then
    plugin_iface_check || err=1
    printf '[selfcheck] 旧版外部能力接口版本检查通过（期望 %s）\n' "$PLUGIN_IFACE_EXPECTED"
  fi

  # 4) 模组数量为 0 时报 error（"检查器零检查却报绿"教训）
  if [ "${#RD_MOD_ORDER[@]}" -eq 0 ] || [ "$n_cmd" -eq 0 ]; then
    printf '[selfcheck] [error] 没有发现任何模组/命令 → 自检不成立\n' >&2; err=2
  fi
  if [ "$err" = 0 ]; then
    printf '[selfcheck] 结论：模组清单、处理器与契约一致\n'; return 0
  else
    printf '[selfcheck] 结论：有不一致，见上面 [error]\n' >&2; return 1
  fi
}
