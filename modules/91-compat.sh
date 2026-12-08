#!/bin/bash
# =============================================================================
# rdsh 模组：compat — 兼容性矩阵（rdsh 版本 / 模组 iface / DSH 版本范围）
# =============================================================================
# rdsh-module: id=compat
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=兼容性检查：模组 iface、rdsh 要求、已装 DSH 版本范围
# rdsh-module: command=compat:cmd_compat
# rdsh-module: end

compat_dsh_versions() {  # 已管理检出的版本（去重、语义排序）
  local e v
  for e in ${ENTRIES[@]+"${ENTRIES[@]}"}; do
    v="$(entry_field "$e" 1)"
    [ -n "$v" ] && printf '%s\n' "$v"
  done | sort -u -V
}

cmd_compat() {
  local json=0 a mid v status rc=0 warn_n=0 err_n=0
  for a in "$@"; do
    case "$a" in
      --json) json=1 ;;
      -h|--help)
        cat <<'USAGE'
rdsh compat —— 兼容性矩阵

用法:
  rdsh compat            人读报告
  rdsh compat --json     机器可读

检查:
  * 每个模组的 iface 是否等于本机期望（内置 2 / 外部 1）
  * 模组声明的 rdsh 版本范围是否覆盖本机 rdsh
  * 模组声明的 DSH 版本范围是否覆盖每个已管理检出
退出码：0 全通过 / 1 有 warn / 2 有 error
USAGE
        return 0 ;;
      *) die "未知参数：$a" ;;
    esac
  done

  local -a dshvers=()
  while IFS= read -r v; do [ -n "$v" ] && dshvers+=("$v"); done < <(compat_dsh_versions)

  if [ "$json" = "1" ]; then
    {
      printf '{"rdsh_version":%s,"module_iface":%s,"exec_iface":%s,"dsh_versions":[' \
        "$(printf '%s' "$RDSH_VERSION" | jq -R .)" "$RDSH_MODULE_IFACE" "$RDSH_EXEC_IFACE"
      local first=1
      for v in ${dshvers[@]+"${dshvers[@]}"}; do
        [ "$first" = "1" ] || printf ','; first=0
        printf '%s' "$v" | jq -R .
      done
      printf '],"modules":['
      first=1
      for mid in "${RD_MOD_ORDER[@]}"; do
        [ "$first" = "1" ] || printf ','; first=0
        local iface_ok="true" rdsh_ok="true" dsh_ok="true" reason=""
        [ "${RD_MOD_IFACE[$mid]}" = "$RDSH_MODULE_IFACE" ] || { iface_ok="false"; reason="iface"; }
        if [ -n "${RD_MOD_RDSH[$mid]:-}" ] && ! version_in_range "$RDSH_VERSION" "${RD_MOD_RDSH[$mid]}"; then
          rdsh_ok="false"; reason="${reason:+$reason,}rdsh"
        fi
        if [ -n "${RD_MOD_DSH[$mid]:-}" ]; then
          for v in ${dshvers[@]+"${dshvers[@]}"}; do
            version_in_range "$v" "${RD_MOD_DSH[$mid]}" || { dsh_ok="false"; reason="${reason:+$reason,}dsh:$v"; }
          done
        fi
        jq -cn --arg id "$mid" --arg kind "${RD_MOD_KIND[$mid]}" --arg ver "${RD_MOD_VERSION[$mid]}" \
          --argjson iface "${RD_MOD_IFACE[$mid]}" --argjson iface_ok "$iface_ok" \
          --argjson rdsh_ok "$rdsh_ok" --argjson dsh_ok "$dsh_ok" --arg reason "$reason" \
          --arg rq "${RD_MOD_RDSH[$mid]:-}" --arg dq "${RD_MOD_DSH[$mid]:-}" \
          '{id:$id,kind:$kind,version:$ver,iface:$iface,iface_ok:$iface_ok,rdsh_ok:$rdsh_ok,dsh_ok:$dsh_ok,reason:$reason,rdsh_required:$rq,dsh_required:$dq}'
      done
      printf ']}'
    } | jq .
    return 0
  fi

  printf 'rdsh %s（模块 iface %s，外部能力 iface %s）\n' "$RDSH_VERSION" "$RDSH_MODULE_IFACE" "$RDSH_EXEC_IFACE"
  printf '已管理 DSH 版本：%s\n' "${dshvers[*]:-（无）}"
  printf '\n%-16s %-6s %-9s %-10s %-12s %-18s %s\n' '模组' 'kind' '版本' 'iface' 'rdsh 要求' 'dsh 要求' '状态'
  for mid in "${RD_MOD_ORDER[@]}"; do
    local st="OK" note="" iface_ok=1
    if [ "${RD_MOD_IFACE[$mid]}" != "$RDSH_MODULE_IFACE" ]; then
      st="ERROR"; note="iface ${RD_MOD_IFACE[$mid]}"; iface_ok=0; err_n=$((err_n+1))
    fi
    if [ -n "${RD_MOD_RDSH[$mid]:-}" ] && ! version_in_range "$RDSH_VERSION" "${RD_MOD_RDSH[$mid]}"; then
      st="ERROR"; note="需 rdsh ${RD_MOD_RDSH[$mid]}"; err_n=$((err_n+1))
    fi
    if [ -n "${RD_MOD_DSH[$mid]:-}" ]; then
      for v in ${dshvers[@]+"${dshvers[@]}"}; do
        if ! version_in_range "$v" "${RD_MOD_DSH[$mid]}"; then
          [ "$st" = "OK" ] && st="WARN"
          note="${note:+$note; }DSH $v 不在 ${RD_MOD_DSH[$mid]}"
          warn_n=$((warn_n+1))
        fi
      done
    fi
    printf '%-16s %-6s %-9s %-10s %-12s %-18s %s\n' "$mid" "${RD_MOD_KIND[$mid]}" "${RD_MOD_VERSION[$mid]}" \
      "${RD_MOD_IFACE[$mid]}" "${RD_MOD_RDSH[$mid]:--}" "${RD_MOD_DSH[$mid]:--}" "$st${note:+（$note）}"
  done
  printf '\n外部能力接口（plugins.d）：期望 iface %s\n' "$PLUGIN_IFACE_EXPECTED"
  if plugin_iface_check 2>/dev/null; then printf '  通过\n'; else printf '  有发现（见上）\n'; err_n=$((err_n+1)); fi
  printf '\n结论：'
  if [ "$err_n" -gt 0 ]; then printf '有 %s 个 error / %s 个 warn\n' "$err_n" "$warn_n" >&2; return 2
  elif [ "$warn_n" -gt 0 ]; then printf '有 %s 个 warn\n' "$warn_n"; return 1
  else printf '全部通过\n'; return 0; fi
}
