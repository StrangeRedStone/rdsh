#!/bin/bash
# =============================================================================
# rdsh 模组：entries — 检出清单、.map、目标解析与版本条目模型
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=entries
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=检出清单、.map、目标解析与版本条目模型
# rdsh-module: end

# ---------------- 映射文件 .map：dir|名称|数据 / ext|路径|数据 ----------------
MAP_DIRS=()    # 名称|数据
MAP_EXTS=()    # 路径|数据
load_map() {
  MAP_DIRS=(); MAP_EXTS=()
  [ -f "$MAP_FILE" ] || return 0
  local line kind k v
  while IFS= read -r line || [ -n "$line" ]; do
    [ -n "$line" ] || continue
    IFS='|' read -r kind k v <<<"$line"
    case "$kind" in
      dir ) MAP_DIRS+=("$k|${v:-}") ;;
      ext ) [ -d "$k" ] && MAP_EXTS+=("$k|${v:-}") ;;
    esac
  done < "$MAP_FILE"
}
add_map_line() {  # <完整行>
  printf '%s\n' "$1" >> "$MAP_FILE"
}

data_home_for_name() {  # <检出目录名> <版本> [对象键] → 数据目录（.map 优先，其次 DATA_ROOT/<键>）
  # 键 != 版本（同版本第二份起）→ 数据 home 也分开：$DATA_ROOT/<键>。
  # 否则两份检出会写同一个 DSH_HOME（workspace.json/settings 互相踩），这正是 B7 要解决的。
  local base="$1" ver="$2" key="${3:-$2}" row k v fb
  fb=$(printf '%s/%s' "$DATA_ROOT" "$key")
  for row in "${MAP_DIRS[@]:-}"; do
    IFS='|' read -r k v <<<"$row"
    [ "$k" = "$base" ] || continue
    if [ -z "$v" ]; then printf '%s' "$fb"; return; fi
    if [ -d "$v" ]; then printf '%s' "$v"; return; fi
    # 映射目标已不存在（如 ~/.dsh 已迁移）→ 新布局有数据就自动切换
    if [ -d "$fb" ]; then
      warn "数据已迁移：$v 不存在，改用新布局 $fb（可删 .map 中该行）" >&2
      printf '%s' "$fb"; return
    fi
    printf '%s' "$v"; return   # 都不在 → 由 ensure_data_home 明确报错
  done
  printf '%s' "$fb"
}

# ---------------- 条目：version | dir | base | data ----------------
ENTRIES=()
collect_entries() {
  ENTRIES=()
  local d base ver data
  for d in "$MANAGE_ROOT"/*/; do
    [ -d "$d" ] || continue
    base=$(basename "${d%/}")
    [ "$base" = "Rdsh.sh" ] && continue
    [ "$base" = ".map" ] && continue
    # 只认真正像 dsh 检出的目录：根须有 package.json。
    # 否则本工具自带的 docs/ examples/ 等目录会被误列成"版本"。
    [ -f "$d/package.json" ] || continue
    ver=$(read_version "${d%/}")
    data=$(data_home_for_name "$base" "$ver" "$(key_for_dir "${d%/}" "$ver")")
    ENTRIES+=("$ver|${d%/}|$base|$data")
  done
  local row path v data def
  for row in "${MAP_EXTS[@]:-}"; do
    [ -n "$row" ] || continue
    IFS='|' read -r path v <<<"$row"
    [ -d "$path" ] || continue
    ver=$(read_version "$path")
    [ -n "$v" ] && data="$v" || data=$(printf '%s/%s' "$DATA_ROOT" "$(key_for_dir "$path" "$ver")")
    ENTRIES+=("$ver|${path%/}|$(basename "$path")|$data")
  done
  if [ "${#ENTRIES[@]}" -eq 0 ]; then
    # state/du 这类子命令在"还没有任何检出"时也要能跑（只看账本/只看衍生物）
    [ "${ALLOW_NO_ENTRIES:-0}" = "1" ] && return 0
    die "未找到任何 dsh 检出（$MANAGE_ROOT 下无版本目录，也无 .map 外部登记）"
  fi
}

sort_entries() {  # current 固定序号 1；其余按版本语义倒序（最新在前）
  # 用户 2026-12-13 定：current 与序号 1 对应，避免误开新下载但未启用的版本。
  # 同版本多份时**必须确定**：主键版本倒序、次键检出目录名升序 ——
  # 否则"谁先拿到裸版本号"取决于 glob/sort 的任意顺序（B7 实测踩到）
  local -a cur=() rest=() tmp=()
  local e line v base key role
  for e in "${ENTRIES[@]}"; do
    key="$(entry_key "$e")"
    role="$(state_role_of "$key")"
    if [ "$role" = "current" ]; then cur+=("$e"); else rest+=("$e"); fi
  done
  for e in "${rest[@]}"; do
    v="${e%%|*}"; base="${e#*|}"; base="${base%%|*}"
    tmp+=("$v|$base|$e")
  done
  if [ "${#tmp[@]}" -gt 0 ]; then
    mapfile -t tmp < <(printf '%s\n' "${tmp[@]}" | sort -t'|' -k1,1Vr -k2,2)
  fi
  ENTRIES=("${cur[@]}")
  for line in "${tmp[@]}"; do ENTRIES+=("${line#*|*|}"); done
}

entry_field() {  # <entry> <1..4> = version|dir|base|data
  local e="$1" n="$2"
  IFS='|' read -r f1 f2 f3 f4 <<<"$e"
  case "$n" in 1) printf '%s' "$f1";; 2) printf '%s' "$f2";; 3) printf '%s' "$f3";; 4) printf '%s' "$f4";; esac
}

# 对象键 = 同版本多份的**身份**。规则（B7）：
#   ① 账本里已登记的键（同一 dir）→ 权威，永不变
#   ② 检出内 .installed 的 key= 回声 → 脱离账本时仍自描述
#   ③ 目录名尾部的 -N（fetch 造第二份时的默认命名）→ 未登记也能自描述
#   ④ 都没有 → 版本号（首份）
# 关键：**不按"现有份数"现算**。身份一旦分配就不变、不压缩、不重用（删了留墓碑）。
key_for_dir() {  # <检出目录> <版本> → 对象键
  local dir="$1" ver="$2" k bn inner
  dir="$(readlink -f "$dir" 2>/dev/null || printf '%s' "$dir")"
  k="$(state_key_for_dir "$dir")"
  [ -n "$k" ] && { printf '%s' "$k"; return 0; }
  if [ -f "$dir/.installed" ]; then
    k="$(sed -nE 's/^key=(.*)$/\1/p' "$dir/.installed" 2>/dev/null | tail -1)"
    [ -n "$k" ] && { printf '%s' "$k"; return 0; }
  fi
  bn="$(basename "$dir")"
  case "$bn" in
    *-"$ver"-*)
      inner="${bn##*-"$ver"-}"
      case "$inner" in ''|*[!0-9]*) ;; *) printf '%s-%s' "$ver" "$inner"; return 0 ;; esac
      ;;
  esac
  printf '%s' "$ver"
}

entry_key() {  # <entry> → 对象键
  key_for_dir "$(entry_field "$1" 2)" "$(entry_field "$1" 1)"
}

state_next_key() {  # <版本> → 下一个可用键（max+1）
  # **含已退休墓碑**（账本里的 retired 行）与磁盘上的目录名尾号 —— 绝不重用编号，
  # 否则旧引用（日志名/备份名/回收清单/基线记录）会静默指向另一个对象。
  local ver="$1" k n max=1 d bn inner
  while IFS= read -r k; do
    [ -n "$k" ] || continue
    case "$k" in
      "$ver") ;;
      "$ver"-[0-9]*) n="${k##*-}"; [ "$n" -gt "$max" ] 2>/dev/null && max="$n" ;;
    esac
  done < <(state_keys)
  for d in "$MANAGE_ROOT"/*/; do
    [ -d "$d" ] || continue
    bn="$(basename "$d")"
    case "$bn" in
      *-"$ver"-*)
        inner="${bn##*-"$ver"-}"
        case "$inner" in ''|*[!0-9]*) ;; *) [ "$inner" -gt "$max" ] 2>/dev/null && max="$inner" ;; esac
        ;;
    esac
  done
  printf '%s-%s' "$ver" "$((max+1))"
}

built_status() {
  local dir="$1"
  if [ -d "$dir/node_modules" ] && [ -f "$dir/.installed" ]; then echo '就绪'
  elif [ -d "$dir/node_modules" ]; then echo '缺.installed'
  elif [ -f "$dir/.installed" ]; then echo '缺node_modules'
  else echo '未安装'; fi
}
data_state() {
  local d="$1"
  if [ -d "$d" ] && [ -n "$(ls -A "$d" 2>/dev/null)" ]; then echo '有数据'; else echo '空(首启自动初始化)'; fi
}

list_entries() {
  local i=1 e ver dir base data key role
  printf '\n可用 dsh 版本：\n'
  for e in "${ENTRIES[@]}"; do
    ver=$(entry_field "$e" 1); dir=$(entry_field "$e" 2); base=$(entry_field "$e" 3); data=$(entry_field "$e" 4)
    key=$(entry_key "$e"); role="$(state_role_of "$key")"
    printf '  [%d] %-20s %-12s %-16s 检出: %s\n' "$i" "$key" "$(built_status "$dir")" "$role" "$base"
    printf '       数据: %s (%s)\n' "$data" "$(data_state "$data")"
    i=$((i+1))
  done
  printf '       角色来自状态账本：rdsh state（current/baseline/retire-candidate/retired/installed）\n'
}

pick_default() {  # 未指定目标时的默认：current；没有 current 才用最新
  local e
  for e in "${ENTRIES[@]}"; do
    [ "$(state_role_of "$(entry_key "$e")")" = "current" ] && { printf '%s\n' "$e"; return 0; }
  done
  printf '%s\n' "${ENTRIES[0]}"
}

current_entry() {  # 当前 current 条目（无则空）
  local e
  for e in "${ENTRIES[@]}"; do
    [ "$(state_role_of "$(entry_key "$e")")" = "current" ] && { printf '%s\n' "$e"; return 0; }
  done
  return 1
}

# 只保留安全的可打印字符：字母数字 + 空白 + 常见路径/名称符号，
# 其余(控制键、转义序列、箭头残片、括号等)一律剔除。
clean_input() {
  printf '%s' "$1" \
    | sed -e 's/\x1b\[[0-9;]*[A-Za-z]//g' -e 's/\x1b[()][0-9A-Za-z]//g' -e 's/\x1b[=>]//g' \
    | tr -cd '[:alnum:] /._~+@#-'
}

resolve_match() {  # 目标串 → 条目。**先全名精确**（含 -2 次号），再片段匹配
  local arg="$1" found="" e ver base k
  # 第一遍：精确匹配 键 / 版本 / 检出目录名。同版本多份时必须用次号点名
  local -a exact=()
  for e in "${ENTRIES[@]}"; do
    ver=$(entry_field "$e" 1); base=$(entry_field "$e" 3); k=$(entry_key "$e")
    if [ "$arg" = "$k" ] || [ "$arg" = "$ver" ] || [ "$arg" = "$base" ]; then
      exact+=("$e")
    fi
  done
  if [ "${#exact[@]}" -gt 1 ]; then
    die "“$arg” 命中 ${#exact[@]} 份检出（同版本多份并存）。请用次号点名其中之一：
$(for e in "${exact[@]}"; do printf '    %s   → %s\n' "$(entry_key "$e")" "$(entry_field "$e" 2)"; done)"
  fi
  if [ "${#exact[@]}" = "1" ]; then printf '%s\n' "${exact[0]}"; return 0; fi
  # 第二遍：片段匹配（多命中仍报错，不替用户选）
  for e in "${ENTRIES[@]}"; do
    ver=$(entry_field "$e" 1); base=$(entry_field "$e" 3)
    if [[ "$ver" == *"$arg"* ]] || [[ "$base" == *"$arg"* ]]; then
      if [ -n "$found" ] && [ "$found" != "$e" ]; then
        die "“$arg” 匹配到多份（同版本多份并存？）。请用 --list 看次号，或用序号/完整检出目录名
$(for x in "${ENTRIES[@]}"; do printf '    %s\n' "$(entry_key "$x")"; done)"
      fi
      found="$e"
    fi
  done
  [ -n "$found" ] || die "未找到匹配 “$arg” 的版本/项目。可用：$(for e in "${ENTRIES[@]}"; do printf '%s ' "$(entry_key "$e")"; done)（或给出完整检出路径）"
  printf '%s\n' "$found"
}

resolve_index() {  # 序号 -> 条目
  local n="$1" i=1 e
  for e in "${ENTRIES[@]}"; do
    [ "$i" = "$n" ] && { printf '%s\n' "$e"; return; }
    i=$((i+1))
  done
  die "序号 $n 超出范围（共 ${#ENTRIES[@]} 个）"
}

entry_by_dir() {  # 已管理检出（目录）-> 条目；不在管理内输出空
  local want="$1" e dir
  want=$(readlink -f "$want")
  for e in "${ENTRIES[@]}"; do
    dir=$(readlink -f "$(entry_field "$e" 2)")
    [ "$dir" = "$want" ] && { printf '%s\n' "$e"; return; }
  done
}

resolve_target() {  # 目标串 -> 条目。路径若指向未管理的检出则交给调用方做"纳入询问"
  local arg="$1"
  [ -z "$arg" ] && { pick_default; return; }
  [[ "$arg" == ~* ]] && arg="${arg/#\~/$HOME}"
  if [[ "$arg" =~ ^[0-9]+$ ]]; then resolve_index "$arg"; return; fi
  if [ -d "$arg" ] && [ -f "$arg/package.json" ]; then
    local e; e=$(entry_by_dir "$arg")
    [ -n "$e" ] && printf '%s\n' "$e" || printf 'UNMANAGED:%s\n' "$(readlink -f "$arg")"
    return
  fi
  resolve_match "$arg"
}

# ---- 端口与实例：真相层（ss + /proc） ----
# 端口不再硬编码：默认 $WEB_PORT，`--port N` 覆写。所有读写都用"端口"作参数。
