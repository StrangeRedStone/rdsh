#!/bin/bash
# =============================================================================
# rdsh 模组：settings — settings.yaml 的查看、携带与登记
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=settings
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=settings.yaml 的查看、携带与登记
# rdsh-module: dsh=>=0.2.0,<0.3.0
# rdsh-module: command=settings|setting:cmd_settings
# rdsh-module: end

# ---------------- settings：settings.yaml 的携带与登记（B8） ----------------
# 为什么**不**做稳定根软链：settings.yaml 的顶层键随版本 schema 变（实测 0.1.3-alpha.2 有 8 个键、
# 0.1.6-alpha.1 有 12 个）——共享一份会让新版本读到不认识的键、旧版本读到缺失的键。
# 所以：**每版本一份真文件** + 迁移时**显式携带**（schema 感知）+ 在账本里登记（路径 + 指纹）。
settings_file_of() {  # <数据 home | settings.yaml 路径> → settings.yaml 路径
  case "$1" in */settings.yaml) printf '%s' "$1" ;; *) printf '%s/settings.yaml' "${1%/}" ;; esac
}
settings_profile_of() {  # <数据 home> → 0.2.x profile-scoped 配置文件
  printf '%s/profiles/web/cordis.patch.yml' "${1%/}"
}
settings_home_of() {  # <版本|序号|目录|文件> → 数据 home
  local arg="$1" e
  case "$arg" in */settings.yaml) dirname "$arg"; return 0 ;; esac
  if [ -d "$arg" ]; then printf '%s' "${arg%/}"; return 0; fi
  e="$(resolve_target "$arg" 2>/dev/null || true)"
  case "$e" in UNMANAGED:*|"") die "找不到数据 home：$arg（给版本名/序号，或数据目录路径）" ;; esac
  entry_field "$e" 4
}
settings_keys() {  # <文件> → 顶层键（每行一个）
  [ -f "$1" ] && grep -E '^[A-Za-z0-9_.-]+:' "$1" 2>/dev/null | sed -E 's/^([A-Za-z0-9_.-]+):.*/\1/' || true
}
settings_sha8() { [ -f "$1" ] && sha256sum "$1" 2>/dev/null | cut -c1-8 || true; }
settings_block() {  # <文件> <顶层键> → 该键及其后续行（到下一个顶层键为止）
  awk -v k="$2" '
    /^[A-Za-z0-9_.-]+:/ { cur=$0; sub(/:.*/,"",cur); if (cur==k) { print; p=1; next } else { p=0 } }
    { if (p) print }
  ' "$1"
}

settings_register() {  # <数据 home | settings.yaml>：把路径与指纹写进账本（+ 回声 + 流水）
  local file home k sha d
  file="$(settings_file_of "$1")"; home="$(dirname "$file")"
  [ -f "$file" ] || { warn "settings 登记：文件不存在（$file）"; return 0; }
  k="$(state_key_for_data "$home")"
  if [ -z "$k" ]; then warn "settings 登记：$home 不在账本里 → 跳过（跑 rdsh state --init）"; return 0; fi
  sha="$(settings_sha8 "$file")"
  state_kv_set "$k" settings "$file"
  state_kv_set "$k" settings_sha "$sha"
  d="$(state_kv_get "$k" dir)"; [ -n "$d" ] && state_echo_installed "$d"
  state_journal settings "$k" "登记 $file sha=$sha keys=$(settings_keys "$file" | grep -c . || true)"
  log "账本已登记 settings：$k ← $file（sha $sha）"
}

settings_carry() {  # <源 home|文件> <目标 home|文件> [--dry-run]
  local src dst dry=0
  src="$(settings_file_of "$1")"; dst="$(settings_file_of "$2")"
  [ "${3:-}" = "--dry-run" ] && dry=1
  if [ ! -f "$src" ]; then
    local sp; sp="$(settings_profile_of "$(dirname "$src")")"
    if [ -f "$sp" ]; then
      warn "源是 0.2.x profile-scoped（$sp），没有 settings.yaml 可携带 → 跳过"
    else
      warn "源没有 settings.yaml：$src（无事可做）"
    fi
    return 0
  fi
  if [ ! -f "$dst" ]; then
    if [ "$dry" = "1" ]; then printf '  [dry-run] 整份携带 %s → %s（目标还没有 settings.yaml，无法做 schema 对照）\n' "$src" "$dst"; return 0; fi
    cp -p "$src" "$dst"
    warn "目标 home 还没有 settings.yaml → 无法做 schema 对照，已**整份**携带；首次启动后请核对"
    settings_register "$dst"
    return 0
  fi
  # 两份都在 → schema 感知合并：同名键取**源**的值（用户的选择）；只在目标里的键（新 schema 自己的）保留；
  # 只在源里的键（新版本没声明）也带上，但放在带标记的附带块里并告警。
  # 注意：`local -a x` 只是声明；`set -u` 下 ${#x[@]} 仍会报"未绑定变量" → 必须显式初始化
  local -a okeys=() nkeys=() shared=() only_src=() only_dst=()
  mapfile -t okeys < <(settings_keys "$src")
  mapfile -t nkeys < <(settings_keys "$dst")
  local k
  for k in "${okeys[@]}"; do [ -n "$k" ] || continue
    if printf '%s\n' "${nkeys[@]}" | grep -qxF "$k"; then shared+=("$k"); else only_src+=("$k"); fi
  done
  for k in "${nkeys[@]}"; do [ -n "$k" ] || continue
    printf '%s\n' "${okeys[@]}" | grep -qxF "$k" || only_dst+=("$k")
  done
  log "settings 携带：共有键 ${#shared[@]} 个（取源值）/ 目标独有 ${#only_dst[@]} 个（保留 = 新 schema）/ 源独有 ${#only_src[@]} 个（附带并告警）"
  if [ "${#only_src[@]}" -gt 0 ]; then
    warn "源独有的键（新版本可能不认识，已附带但可能被忽略）：${only_src[*]}"
  fi
  if [ "$dry" = "1" ]; then
    printf '  [dry-run] 将写 %s（旧文件先挪进回收站）\n' "$dst"
    for k in "${shared[@]}"; do
      local ob nb; ob="$(settings_block "$src" "$k")"; nb="$(settings_block "$dst" "$k")"
      [ "$ob" = "$nb" ] && continue
      if [ "$(printf '%s\n' "$ob" | grep -c .)" = "1" ] && [ "$(printf '%s\n' "$nb" | grep -c .)" = "1" ]; then
        printf '    ~ %s: %s → %s\n' "$k" "${nb#*: }" "${ob#*: }"
      else
        printf '    ~ %s: 内容不同（%s 行 → %s 行）\n' "$k" "$(printf '%s\n' "$nb" | grep -c .)" "$(printf '%s\n' "$ob" | grep -c .)"
      fi
    done
    return 0
  fi
  local tmp="$dst.rdsh-carry.$$"
  : > "$tmp"
  # 目标的前导注释（第一个顶层键之前的内容）
  awk '/^[A-Za-z0-9_.-]+:/{exit} {print}' "$dst" >> "$tmp"
  for k in "${nkeys[@]}"; do
    [ -n "$k" ] || continue
    if printf '%s\n' "${shared[@]}" | grep -qxF "$k"; then settings_block "$src" "$k" >> "$tmp"; else settings_block "$dst" "$k" >> "$tmp"; fi
  done
  if [ "${#only_src[@]}" -gt 0 ]; then
    ( umask 022
      printf '\n# --- rdsh 携带自其他版本：以下键在目标版本的 settings.yaml 里没有声明（可能被忽略）---\n' >> "$tmp" )
    for k in "${only_src[@]}"; do settings_block "$src" "$k" >> "$tmp"; done
  fi
  trash_mv --label "settings-carry-$(basename "$(dirname "$dst")")" --reason "settings 携带前的旧文件" "$dst" >/dev/null 2>&1 || true
  mv -f "$tmp" "$dst"
  settings_register "$dst"
  log "settings 携带完成：$dst（sha $(settings_sha8 "$dst")）"
}

cmd_settings() {
  local sub="${1:-show}"; [ $# -gt 0 ] && shift
  case "$sub" in
    show|ls|list)
      local arg="${1:-}" k home file sha reg nk
      log "settings 一览（0.1.x：每版本一份 settings.yaml；0.2.x：profile-scoped，配置在 profiles/web/cordis.patch.yml）"
      local -a keys_sel=()
      if [ -n "$arg" ]; then
        local e; e="$(resolve_target "$arg" 2>/dev/null || true)"
        case "$e" in UNMANAGED:*|"") die "找不到对象：$arg" ;; esac
        keys_sel=("$(entry_key "$e")")
      else
        mapfile -t keys_sel < <(state_keys)
      fi
      for k in "${keys_sel[@]}"; do
        [ -n "$k" ] || continue
        home="$(state_kv_get "$k" data)"; file="$(settings_file_of "${home:-/nonexistent}")"
        reg="$(state_kv_get "$k" settings_sha)"
        if [ -f "$file" ]; then
          sha="$(settings_sha8 "$file")"; nk="$(settings_keys "$file" | grep -c . || true)"
          printf '  %-18s %s\n' "$k" "$file"
          printf '      %s 字节  顶层键 %s 个  sha %s%s\n' "$(stat -c %s "$file")" "${nk:-0}" "$sha" \
            "$([ -n "$reg" ] && { [ "$reg" = "$sha" ] && printf '  [与账本一致]' || printf '  [⚠️ 与账本不符：账本记 %s]' "$reg"; })"
          printf '      键：%s\n' "$(settings_keys "$file" | tr '\n' ' ')"
        else
          local prof; prof="$(settings_profile_of "${home:-/nonexistent}")"
          if [ -f "$prof" ]; then
            printf '  %-18s %s（不存在）\n' "$k" "$file"
            printf '      0.2.x profile-scoped：%s（%s 字节；配置在 profile，不再用 settings.yaml）\n' "$prof" "$(stat -c %s "$prof")"
          else
            printf '  %-18s %s（不存在）%s\n' "$k" "$file" "$([ -n "$reg" ] && printf '  [账本记 sha %s]' "$reg")"
          fi
        fi
      done
      ;;
    keys)
      local h f prof; h="$(settings_home_of "${1:?用法: rdsh settings keys <版本|目录>}")"
      f="$(settings_file_of "$h")"; prof="$(settings_profile_of "$h")"
      if [ -f "$f" ]; then
        settings_keys "$f" | sed 's/^/  /'
      elif [ -f "$prof" ]; then
        log "0.2.x profile-scoped：$prof（不是 settings.yaml，没有 settings 顶层键可列）"
      else
        warn "既没有 settings.yaml 也没有 $prof"
      fi
      ;;
    carry)
      local s1="${1:-}" s2="${2:-}" dr=0
      [ -n "$s1" ] && [ -n "$s2" ] || die '用法: rdsh settings carry <源版本|目录> <目标版本|目录> [--dry-run]'
      [ "${3:-}" = "--dry-run" ] && dr=1
      settings_carry "$(settings_home_of "$s1")" "$(settings_home_of "$s2")" $([ "$dr" = 1 ] && printf -- '--dry-run')
      ;;
    register)
      settings_register "$(settings_home_of "${1:?用法: rdsh settings register <版本|目录>}")"
      ;;
    -h|--help|help)
      cat <<'USAGE'
rdsh settings —— settings.yaml 的查看 / 携带 / 登记

用法:
  rdsh settings show [<目标>]                各对象的 settings 路径 / 顶层键 / 指纹（与账本是否一致）
  rdsh settings keys <目标>                  只看顶层键（判断 schema 差异用）
  rdsh settings carry <源> <目标> [--dry-run]  **schema 感知**携带：
                                             同名键取源值（用户的选择）、目标独有键保留（新 schema）、
                                             源独有键附带并告警；旧文件先进回收站
  rdsh settings register <目标>              把路径与 sha 指纹登记进账本（含回声与流水）

为什么不做稳定根软链：顶层键随版本 schema 变（实测 0.1.3 有 8 键、0.1.6 有 12 键），
共享一份会让新版本读到不认识的键、旧版本读到缺失的键。所以每版本一份真文件 + 显式携带 + 账本登记。
USAGE
      ;;
    *) die '用法: rdsh settings [show|keys|carry|register]（--help 看用法）' ;;
  esac
}

