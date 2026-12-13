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

help_commands_of_module() {  # <模组id> → 排序后的主命令名（别名不单列）
  local mid="$1" c
  for c in "${!RD_CMD_MODULE[@]}"; do
    [ "${RD_CMD_MODULE[$c]}" = "$mid" ] && [ "${RD_CMD_PRIMARY[$c]:-$c}" = "$c" ] && printf '%s\n' "$c"
  done | sort
}


help_desc() {  # <主命令> → 一句话；缺省用模组简介
  case "$1" in
    start) echo '启动 dsh 实例（默认后台 + 端口递增；默认 current）' ;;
    list) echo '列出已管理版本（current 固定序号 1）' ;;
    status) echo '运行实例 + 数据目录总览' ;;
    stop) echo '停止实例（默认 current；--all 从大到小）' ;;
    debug) echo '可丢弃调试沙箱：new/start/stop/ls/add/detach/rm/env' ;;
    exec) echo '在指定环境跑一次性命令（省略目标 = current）' ;;
    cd) echo '进入目标目录的子 shell；--print 只打印路径' ;;
    add) echo '把检出纳入管理（iso/link/body）' ;;
    install) echo 'pnpm install + build（省略目标 = current）' ;;
    uninstall) echo '退回未安装态（默认只出计划）' ;;
    plugin) echo '外部能力（plugins.d）脚手架与自检' ;;
    plugins) echo '插件权威副本 ↔ 各 home 副本（转发 plugin-sync）' ;;
    data) echo '显示/打开数据目录（省略目标 = current）' ;;
    backup) echo '数据 home / 状态账本的本地快照' ;;
    base) echo '基目录 BASE 的查看/搬迁/重绑' ;;
    logs) echo '查看/清理启动日志（默认 current）' ;;
    state) echo '状态账本：角色/流水/迁移记录/初始化' ;;
    du) echo '衍生物账本：回收站/快照/调试/日志体积' ;;
    trash) echo '回收站查看与还原' ;;
    restore) echo '从快照/克隆/远端恢复' ;;
    settings) echo 'settings.yaml 的查看/携带/登记' ;;
    retire) echo '版本退役：五类足迹整体回收' ;;
    module) echo '模组管理：清单/索引/安装/移除/校验' ;;
    index) echo '列网络索引里的可安装外部模组' ;;
    search) echo '搜索网络索引' ;;
    selfupdate) echo 'rdsh 自更新：备份→校验→原子替换→回滚' ;;
    compat) echo '兼容性矩阵：iface/rdsh/DSH 版本范围' ;;
    bridge) echo '给 dsh 插件的门面契约' ;;
    restart) echo '重启当前 dsh（转发 rdsh-restart.sh）' ;;
    wake) echo '唤醒台账：重启后继续做什么' ;;
    fetch) echo '远端 dsh 版本列举 / 拉取（默认最近 20）' ;;
    patch) echo '检出补丁集 apply/revert/list' ;;
    doctor) echo '九维只读体检（环境/检出/数据/插件/账本/链接/日志/配置/磁盘）' ;;
    scan) echo '隐私守卫：私钥/令牌/凭据/会话数据' ;;
    selfcheck) echo '模组清单 / 处理器 / 契约一致性自检' ;;
    help) echo '帮助：按模组或命令查看说明' ;;
    version) echo 'rdsh 版本与模组接口版本' ;;
    *) echo "$1" ;;
  esac
}

help_usage() {  # <主命令> → 一行用法
  case "$1" in
    start) echo 'rdsh start [目标…] [--dry-run] [--port N] [--foreground] [--no-open]' ;;
    stop) echo 'rdsh stop [目标|端口] [--all] [--dry-run] [--probe]' ;;
    list) echo 'rdsh list' ;;
    status) echo 'rdsh status' ;;
    exec) echo 'rdsh exec [目标] -- <命令…>' ;;
    cd) echo 'rdsh cd [目标] [--print] [--manage] [--list|--json] [--exec -- <命令…>]' ;;
    data) echo 'rdsh data [-o] [目标]' ;;
    install) echo 'rdsh install [目标]' ;;
    uninstall) echo 'rdsh uninstall [目标] [--apply]' ;;
    logs) echo 'rdsh logs [-f] [-o] [--clean] [目标]' ;;
    debug) echo 'rdsh debug new|start|stop|ls|add|detach|rm|env' ;;
    fetch) usage_fetch 2>/dev/null || echo 'rdsh fetch [5] [rc|alpha] / <版本>' ;;
    module) echo 'rdsh module list|index|search|sources|install|remove|check' ;;
    index) echo 'rdsh index [--refresh] [--json] [N|-n N|-a]' ;;
    search) echo 'rdsh search <关键词> [-n N|-a]' ;;
    state) echo 'rdsh state [list|show|role|render|sync|journal|rebind|rename]' ;;
    backup) echo 'rdsh backup [目标|--all] [--snapshot|--full] [--verify] [--list]' ;;
    restore) echo 'rdsh restore --list | --type <类> [--from <源>] [--diff] [--merge]' ;;
    trash) echo 'rdsh trash ls | restore <条目|--last>' ;;
    base) echo 'rdsh base [路径] [--set|--unset|--dry-run]' ;;
    settings) echo 'rdsh settings show|keys|carry|register' ;;
    compat) echo 'rdsh compat [--json]' ;;
    selfupdate) echo 'rdsh selfupdate [--from <目录>] [--dry-run] [--quick]' ;;
    help) echo 'rdsh help [命令|模组]' ;;
    *) echo "rdsh $1" ;;
  esac
}


cmd_help() {
  local topic="${1:-}"
  if [ -n "$topic" ]; then
    if [ "$topic" = "help" ]; then
      printf 'rdsh help — 帮助：按模组或命令查看说明\n  用法：%s\n' "$(help_usage help)"
      return 0
    fi
    # 1) 命令（别名也解析到主命令）
    if [ -n "${RD_CMD_HANDLER[$topic]:-}" ]; then
      local mid="${RD_CMD_MODULE[$topic]}"
      local primary="${RD_CMD_PRIMARY[$topic]:-$topic}"
      local group="${RD_CMD_GROUP[$topic]:-$topic}"
      local aliases="${group#*|}"; [ "$aliases" = "$group" ] && aliases=""
      printf 'rdsh %s — %s\n' "$primary" "$(help_desc "$primary")"
      [ -n "$aliases" ] && printf '  别名：%s\n' "${aliases//|/, }"
      printf '  用法：%s\n' "$(help_usage "$primary")"
      printf '  模组：%s（%s v%s，iface %s）\n' "$mid" "${RD_MOD_KIND[$mid]:-}" \
        "${RD_MOD_VERSION[$mid]:-?}" "${RD_MOD_IFACE[$mid]:-?}"
      local row; row="$(help_bridge_row "$primary")"
      [ -n "$row" ] && printf '  契约：%s\n' "$row"
      if declare -F "usage_$primary" >/dev/null 2>&1; then "usage_$primary"; fi
      return 0
    fi
    # 2) 模组
    if [ -n "${RD_MOD_FILE[$topic]:-}" ]; then
      printf '模组 %s — %s\n' "$topic" "${RD_MOD_SUMMARY[$topic]}"
      printf '  版本 %s / iface %s / kind %s\n' "${RD_MOD_VERSION[$topic]}" "${RD_MOD_IFACE[$topic]}" "${RD_MOD_KIND[$topic]}"
      local c
      printf '  命令：\n'
      local ncmd=0
      while IFS= read -r c; do
        [ -n "$c" ] || continue
        ncmd=$((ncmd+1))
        printf '    rdsh %-16s %s\n' "$c" "$(help_desc "$c")"
      done < <(help_commands_of_module "$topic")
      [ "$ncmd" -eq 0 ] && printf '    （该模组不直接提供命令）\n'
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
      local group="${RD_CMD_GROUP[$c]:-$c}" aliases="${RD_CMD_GROUP[$c]:-}"
      aliases="${aliases#*|}"; [ "$aliases" = "${RD_CMD_GROUP[$c]:-}" ] && aliases=""
      printf '    rdsh %-16s %-10s %s\n' "$c" "${aliases:+(${aliases//|/, })}" "$(help_desc "$c")"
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
