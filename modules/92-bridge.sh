#!/bin/bash
# =============================================================================
# rdsh 模组：bridge — 给 dsh 插件的门面契约
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=bridge
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=给 dsh 插件的门面契约
# rdsh-module: command=bridge:cmd_bridge
# rdsh-module: end

# ---------------- bridge：给 dsh 插件的**门面契约**（B9） ----------------
# 作法：**功能靠外部脚本，界面靠 dsh 插件**。
#   于是插件不该自己实现任何逻辑 —— 它只需要知道"rdsh 有哪些能力、怎么调、危险等级"。
#   这里把能力清单变成**机器可读契约**（`rdsh bridge --spec --json`），插件只是一个注册器：
#   读清单 → 一个能力注册一个工具 → 每次调用都 `bash Rdsh.sh <子命令> <参数>`。
#   好处：加一个 rdsh 子命令**不用改插件**；危险能力在契约里就标好了默认 dry-run / 要显式 apply。
BRIDGE_SPEC_VERSION=1

bridge_spec_rows() {  # 每行：id|子命令|参数|风险|默认参数|简介
  cat <<'ROWS'
rdsh_list|list||read||列出已管理的所有 dsh 版本（键/角色/检出/数据 home）
rdsh_doctor|doctor|[--only <维度,…>] [--json]|read|--quiet|九维只读体检（环境/检出/数据/插件/账本/链接/日志/配置/磁盘）
rdsh_state|state list [--all]||read||看状态账本：默认隐藏 retired；--all 含墓碑（角色/安装时间/commit/检出与数据 home）
rdsh_scan|scan|--path <目录> / --files <文件…>|read||隐私守卫（私钥/令牌/凭据/会话数据 error；家目录/邮箱/大文件 warn）
rdsh_settings|settings show||read||看各版本 settings.yaml 的路径、顶层键、与账本指纹是否一致
rdsh_wake|wake ls||read||看唤醒台账：重启后会续转哪些会话
rdsh_wake_set|wake add|wake add <会话id> <提示词> [--target <版本>] / wake del <会话id>|write|--dry-run|登记/撤销「重启后继续做什么」（供门面在重启前登记续转）
rdsh_du|du||read||磁盘台账：各版本/数据/快照/回收站占了多少（不动手）
rdsh_backup|backup|<目标…> [--snapshot] [--dry-run]|write|--dry-run|数据 home 快照/备份（硬链接增量）；默认 dry-run，去掉 --dry-run 才落盘
rdsh_restore|restore|<目标> [--type data/assets/state] [--list] [--dry-run]|write|--dry-run|从快照/回收站/git 恢复；先挪后写，默认 dry-run
rdsh_trash_ls|trash ls||read||看回收站条目（时间/标签/体积/原因/原路径/是否已还原）
rdsh_trash_restore|trash restore|--last / <条目名> [--force]|write|--last --dry-run|按清单整份还原（退役与恢复的后路）；目标已存在会跳过，--force 才腾位
rdsh_retire|retire|<目标…> [--apply] [--force]|destructive||退役一个版本（五类足迹）；**默认只出计划**，--apply 才动，--force 才碰回退基线/最后一版
rdsh_restart|restart|[<目标>] [--dry-run] [--probe] [--wake <提示词>] [--session <会话id>]|destructive|--dry-run|重启当前 dsh（转发 rdsh-restart.sh）；--wake + --session 会在重启前登记「重启后继续做什么」；默认 dry-run，真重启要显式去掉
rdsh_cd|cd|[<目标>] [--list/--json] [--enter] [--exec -- <命令…>]|read||打印/进入已管理检出目录（cd 的脚本友好版）
rdsh_selfcheck|selfcheck||read||三份命令清单（help/派发/契约）一致性自检 + 外部能力接口检查
ROWS
  plugin_rows        # 外部能力（plugins.d/）追加进来；没有则不输出
}

cmd_bridge() {
  local sub="" json=0 a
  for a in "$@"; do
    case "$a" in
      --json) json=1 ;;
      --spec|spec|list|ls) sub=spec ;;
      -h|--help|help) sub=help ;;
      *) die "未知参数：$a（rdsh bridge --spec [--json]）" ;;
    esac
  done
  [ -n "$sub" ] || sub=spec
  case "$sub" in
    spec|list)
      local id sc args risk def summary nf
      local -a _seen_ids=()
      plugin_iface_check
      # 自检：清单行必须正好 6 字段（参数里若写了 | 会静默错位——本文件就踩过）
      while IFS= read -r _row; do
        [ -n "$_row" ] || continue
        nf="$(printf '%s' "$_row" | awk -F'|' '{print NF}')"
        [ "$nf" = "6" ] || die "bridge 契约格式错误：期望 6 字段，实际 $nf —— $_row"
        local _id="${_row%%|*}" _x
        for _x in ${_seen_ids[@]+"${_seen_ids[@]}"}; do
          [ "$_x" = "$_id" ] && die "能力 id 撞名：$_id
  → 内置能力与外部能力不能同名；外部能力请用 x- 前缀（例如 x-session-archive）。"
        done
        _seen_ids+=("$_id")
      done < <(bridge_spec_rows)
      if [ "$json" = "1" ]; then
        # 用 jq 构造（**不要**用 printf 拼 JSON）：手写契约里的引号/反斜杠/换行都会被正确转义。
        # 2026-09-30：原先 printf 拼接时，契约文案里一个直引号就产出非法 JSON（smoke-bridge 抓出）。
        if ! command -v jq >/dev/null 2>&1; then
          die 'jq 是 rdsh 的依赖项（bridge --spec --json 用它保证转义正确）'
        fi
        local caps_json
        caps_json="$(while IFS='|' read -r id sc args risk def summary; do
            [ -n "$id" ] || continue
            jq -cn --arg id "$id" --arg sc "$sc" --arg args "$args" --arg risk "$risk" \
                   --arg def "$def" --arg summary "$summary" \
              '{id:$id, subcommand:$sc, args:$args, risk:$risk, default_args:$def, summary:$summary}'
          done < <(bridge_spec_rows) | jq -s '.')" || die '生成能力清单失败（bridge_spec_rows 输出异常？）'
        jq -n --argjson ver "$BRIDGE_SPEC_VERSION" \
              --arg entry "$MANAGE_ROOT/Rdsh.sh" --arg root "$MANAGE_ROOT" --arg base "$BASE" \
              --arg note '插件只做门面：读本清单注册工具，调用时执行 bash <entry> <subcommand> [args]。危险能力在 spec 里已标好默认 dry-run 与是否需要显式 apply。' \
              --argjson caps "$caps_json" \
          '{version:$ver, tool:"rdsh", entry:$entry, manage_root:$root, base:$base, note:$note, capabilities:$caps}'
      else
        log "rdsh 门面契约 v$BRIDGE_SPEC_VERSION（机器可读版：rdsh bridge --spec --json）"
        printf '  %-16s %-14s %-9s %s\n' '能力 id' '子命令' '风险' '默认参数'
        while IFS='|' read -r id sc args risk def summary; do
          [ -n "$id" ] || continue
          printf '  %-16s %-14s %-9s %s\n' "$id" "$sc" "$risk" "${def:--}"
        done < <(bridge_spec_rows)
        printf '\n  约定：插件读清单 → 一个能力注册一个工具 → 调用 `bash %s <子命令> <参数>`。\n' "$MANAGE_ROOT/Rdsh.sh"
        printf '  风险等级：read（只读）/ write（改盘，默认 dry-run）/ destructive（破坏性，默认只出计划或 dry-run）。\n'
      fi
      ;;
    -h|--help|help)
      cat <<'USAGE'
rdsh bridge —— 给 dsh 插件的门面契约（不作实际动作）

用法:
  rdsh bridge --spec           人类可读的能力清单
  rdsh bridge --spec --json    机器可读（插件据此注册工具）

约定（作法：功能靠脚本，界面靠插件）:
  * 能力清单由 rdsh **声明**；插件只是注册器 —— 加一个 rdsh 子命令不用改插件。
  * 插件调用形如：bash "<entry>" <subcommand> <args…>（entry 见 --json 的 entry 字段）。
  * 风险等级 read / write / destructive；write 默认带 --dry-run，destructive 默认只出计划，
    真要动必须显式传 --apply 或去掉 --dry-run —— 门面不替用户变默认。
USAGE
      ;;
    *) die '用法: rdsh bridge --spec [--json]' ;;
  esac
}

