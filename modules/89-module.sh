#!/bin/bash
# =============================================================================
# rdsh 模组：module — 模组清单、网络索引源、安装/移除/校验
# =============================================================================
# rdsh-module: id=module
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=模组管理：本地清单、网络索引（多源）、安装/移除/校验
# rdsh-module: command=module|mod:cmd_module
# rdsh-module: command=index:cmd_index
# rdsh-module: command=search:cmd_search
# rdsh-module: end

MODULE_INDEX_TTL="${RDSH_MODULE_INDEX_TTL:-3600}"

module_index_cache_dir() {
  mkdir -p "$RDSH_MODULE_INDEX_CACHE" || die "建不了索引缓存目录：$RDSH_MODULE_INDEX_CACHE"
  chmod 700 "$RDSH_MODULE_INDEX_CACHE" 2>/dev/null || true
  printf '%s' "$RDSH_MODULE_INDEX_CACHE"
}

module_sources() {  # 每行一个 URL；先环境变量，再配置文件，再默认
  local raw="${RDSH_MODULE_INDEXES:-}" line
  [ -n "$raw" ] || raw="$(cfg_get MODULE_INDEXES 2>/dev/null || true)"
  {
    [ -n "$raw" ] && printf '%s\n' $raw
    if [ -f "$RDSH_MODULE_SOURCES_FILE" ]; then
      while IFS= read -r line; do
        case "$line" in ''|'#'*) continue ;; esac
        printf '%s\n' "$line"
      done < "$RDSH_MODULE_SOURCES_FILE"
    fi
  } | sed 's/[[:space:]]*$//' | awk 'NF && !seen[$0]++'
  # 若上面什么都没输出，给默认源（用子 shell 判断不方便，直接再查一次）
  if [ -z "$raw" ] && [ ! -f "$RDSH_MODULE_SOURCES_FILE" ]; then
    printf '%s\n' "$RDSH_MODULE_INDEX_DEFAULT"
    # 离线兜底：本仓库自带的官方索引也当一个源；远端取不到时仍能列/安装（下载仍要网络或 file://）
    [ -f "${RDSH_SELF_DIR:-}/index.json" ] && printf 'file://%s/index.json\n' "${RDSH_SELF_DIR}"
  fi
}

module_fetch_url() {  # <url> <out>
  case "$1" in
    file://*) cp -f "${1#file://}" "$2" ;;
    http://*|https://*)
      command -v curl >/dev/null 2>&1 || die '需要 curl 才能取网络索引'
      curl -fsSL --connect-timeout 10 --max-time "${RDSH_MODULE_TIMEOUT:-20}" --retry 1 "$1" -o "$2"
      ;;
    *) [ -f "$1" ] && cp -f "$1" "$2" ;;
  esac
}

module_index_refresh_one() {  # <url> <refresh 0/1> <cache>
  local url="$1" force="${2:-0}" cache="$3" age=999999 now tmp src
  # 本地 file:// 源以文件 mtime 为准：索引改过就刷新，避免 TTL 内读到旧条目
  case "$url" in
    file://*) src="${url#file://}" ;;
    /*)       src="$url" ;;
    *)        src="" ;;
  esac
  [ -n "$src" ] && [ -f "$src" ] && [ -s "$cache" ] && [ "$src" -nt "$cache" ] && force=1
  if [ "$force" != "1" ] && [ -s "$cache" ]; then
    now=$(date +%s)
    age=$(( now - $(stat -c %Y "$cache" 2>/dev/null || echo 0) ))
    [ "$age" -le "$MODULE_INDEX_TTL" ] && return 0
  fi
  tmp="$cache.tmp.$$"
  if ! module_fetch_url "$url" "$tmp" 2>/dev/null; then
    rm -f "$tmp"
    [ -s "$cache" ] && { warn "索引源取不到，用旧缓存：$url" >&2; return 0; }
    warn "索引源取不到：$url" >&2
    return 1
  fi
  if ! jq -e '.schema == 1 and (.modules | type == "array")' "$tmp" >/dev/null 2>&1; then
    rm -f "$tmp"
    warn "索引格式不合法（需要 schema=1 + modules 数组）：$url" >&2
    [ -s "$cache" ] && return 0
    return 1
  fi
  mv -f "$tmp" "$cache"
}

module_index_merged_dev() {  # <refresh> → 合并后的 JSON 路径
  local refresh="${1:-0}" dir urls nd ok=0 url cache
  dir="$(module_index_cache_dir)"
  urls="$(module_sources)"
  [ -n "$urls" ] || die '没有配置任何模组索引源'
  nd="$dir/merged.ndjson.$$"
  : > "$nd"
  while IFS= read -r url; do
    [ -n "$url" ] || continue
    cache="$dir/$(printf '%s' "$url" | sha256sum | cut -c1-16).json"
    if module_index_refresh_one "$url" "$refresh" "$cache"; then
      jq -c --arg src "$url" '.modules[] + {_source:$src}' "$cache" >> "$nd" 2>/dev/null || true
      ok=$((ok+1))
    fi
  done <<< "$urls"
  if [ "$ok" -eq 0 ]; then
    rm -f "$nd"
    die "所有索引源都拿不到（网络/URL 问题）。可设 RDSH_MODULE_INDEXES 指向本地 file://…"
  fi
  # 多源合并：同一 id@version 只留**第一个**（源顺序即优先级），避免远端+本地兜底把条目显示两遍
  jq -s '
    reduce .[] as $m ({seen:{}, out:[]};
      ($m.id + "@" + ($m.version|tostring)) as $k
      | if .seen[$k] then . else .seen[$k] = true | .out += [$m] end)
    | {schema:1, modules:.out}' "$nd" > "$dir/merged.json" \
    || { rm -f "$nd"; die '合并索引失败'; }
  rm -f "$nd"
  printf '%s' "$dir/merged.json"
}

module_index_tsv() {  # <merged.json>；空字段用 - 占位，避免 read 合并连续制表符
  jq -r '.modules[] | [.id, .version, (.kind // "exec"), ((.iface // 1)|tostring),
      ((.rdsh // "") | if . == "" then "-" else . end),
      ((.dsh // "") | if . == "" then "-" else . end),
      ((.summary // "") | if . == "" then "-" else . end),
      ((._source // .source // "") | if . == "" then "-" else . end)] | @tsv' "$1"
}

module_pick_entry() {  # <merged> <id> [<version>] → 一行 JSON；失败 rc=1
  local merged="$1" id="$2" ver="${3:-}" best
  best="$(jq -r --arg id "$id" '.modules[] | select(.id==$id) | .version' "$merged" 2>/dev/null | sort -V | tail -1)"
  [ -n "$best" ] || return 1
  [ -n "$ver" ] || ver="$best"
  jq -c --arg id "$id" --arg ver "$ver" \
    '[.modules[] | select(.id==$id and .version==$ver)][0] // empty' "$merged" 2>/dev/null | head -1 | grep . || return 1
}

cmd_module_list() {
  local mid c
  printf '内置模组（随 rdsh 分发，shell，直接载入）：\n'
  printf '  %-14s %-8s %-6s %s\n' 'ID' '版本' 'iface' '简介'
  for mid in "${RD_MOD_ORDER[@]}"; do
    [ "${RD_MOD_KIND[$mid]}" = "shell" ] || continue
    printf '  %-14s %-8s %-6s %s\n' "$mid" "${RD_MOD_VERSION[$mid]}" "${RD_MOD_IFACE[$mid]}" "${RD_MOD_SUMMARY[$mid]}"
  done
  printf '\n外部模组（已安装，exec，独立进程）：\n'
  local f found=0
  while IFS= read -r f; do
    [ -n "$f" ] || continue; found=1
    printf '  %-14s %-8s %-6s %s\n' "$(jq -r '.id' "$f")" "$(jq -r '.version' "$f")" \
      "$(jq -r '.iface // 1' "$f")" "$(jq -r '.summary // ""' "$f")"
  done < <(find -L "$RDSH_MODULE_LOCAL" -mindepth 3 -maxdepth 3 -name module.json -path '*/current/*' 2>/dev/null | sort)
  [ "$found" = "1" ] || printf '  （无；用 rdsh module index 看可安装项）\n'
  printf '\n外部模组目录：%s\n' "$RDSH_MODULE_LOCAL"
  printf '索引源：\n'; module_sources | sed 's/^/  - /'
}

cmd_module_index() {
  local refresh=0 json=0 show_all=0 limit a
  limit="$(rdsh_list_default_limit)"
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --refresh|-f) refresh=1; shift ;;
      --json) json=1; shift ;;
      --all|-a) show_all=1; shift ;;
      --limit|-n)
        [ $# -ge 2 ] || die '--limit 需要数字'
        limit="$2"; shift 2 ;;
      --limit=*) limit="${a#*=}"; shift ;;
      [0-9]*) limit="$a"; shift ;;
      *) die "未知参数：$a" ;;
    esac
  done
  rdsh_list_check_limit "$limit"
  local merged; merged="$(module_index_merged_dev "$refresh")" || exit $?
  if [ "$json" = "1" ]; then cat "$merged"; return 0; fi
  local rows total shown n_shown
  rows="$(module_index_tsv "$merged")"
  total="$(printf '%s\n' "$rows" | grep -c . || true)"
  if [ "$show_all" = "1" ]; then
    shown="$rows"
  else
    shown="$(printf '%s\n' "$rows" | head -n "$limit")"
  fi
  n_shown="$(printf '%s\n' "$shown" | grep -c . || true)"
  printf '可用外部模组（索引缓存：%s）：\n' "$merged"
  printf '  %-18s %-10s %-8s %-6s %-28s %s\n' 'ID' '版本' 'kind' 'iface' 'rdsh 兼容' '简介'
  printf '%s\n' "$shown" | while IFS=$'\t' read -r id ver kind iface rdshreq _dsh summary _src; do
    [ -n "$id" ] || continue
    printf '  %-18s %-10s %-8s %-6s %-28s %s\n' "$id" "$ver" "$kind" "$iface" "${rdshreq:--}" "$summary"
  done
  rdsh_list_footer "$n_shown" "$total" '模组'
  printf '\n安装：rdsh module install <id>[@版本]（默认直接安装；--dry-run 只出计划）\n'
}

cmd_module_search() {
  local kw="" limit show_all=0 a merged rows total shown n_shown
  limit="$(rdsh_list_default_limit)"
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --limit|-n)
        [ $# -ge 2 ] || die '--limit 需要数字'
        limit="$2"; shift 2 ;;
      --limit=*) limit="${a#*=}"; shift ;;
      --all|-a) show_all=1; shift ;;
      -*) die "未知参数：$a" ;;
      *) kw="$a"; shift ;;
    esac
  done
  rdsh_list_check_limit "$limit"
  [ -n "$kw" ] || die '用法: rdsh module search <关键词> [--limit N|--all]'
  merged="$(module_index_merged_dev 0)" || exit $?
  rows="$(jq -r --arg k "$kw" '
    ($k | ascii_downcase) as $kk
    | .modules[]
    | select((.id + " " + (.summary // "") + " " + ((.commands // []) | join(" ")))
        | ascii_downcase | contains($kk))
    | [.id, .version, (.kind // "exec"), (.summary // "")] | @tsv' "$merged")"
  total="$(printf '%s\n' "$rows" | grep -c . || true)"
  if [ "$show_all" = "1" ]; then shown="$rows"; else shown="$(printf '%s\n' "$rows" | head -n "$limit")"; fi
  n_shown="$(printf '%s\n' "$shown" | grep -c . || true)"
  printf '%s\n' "$shown" | while IFS=$'\t' read -r id ver kind summary; do
    [ -n "$id" ] || continue
    printf '%-18s %-10s %-6s %s\n' "$id" "$ver" "$kind" "$summary"
  done
  rdsh_list_footer "$n_shown" "$total" '模组'
}

cmd_module_sources() {
  printf '索引源（按优先级；先出现的同名模组优先）：\n'
  module_sources | nl -ba | sed 's/^/  /'
  printf '\n配置文件：%s\n' "$RDSH_MODULE_SOURCES_FILE"
  printf '覆盖：RDSH_MODULE_INDEXES="url1 url2"（空格分隔）\n'
}

cmd_module_install() {
  local spec="" dry=0 force=0 a id ver merged entry kind url sha size rdshreq dshreq summary
  for a in "$@"; do
    case "$a" in
      --yes|-y) : ;;                       # 兼容旧写法；默认已直接安装
      --dry-run|-n) dry=1 ;;
      --force) force=1 ;;
      -*) die "未知参数：$a" ;;
      *) spec="$a" ;;
    esac
  done
  [ -n "$spec" ] || die '用法: rdsh module install <id>[@版本] [--dry-run] [--force]'
  id="${spec%%@*}"; ver=""
  [ "$spec" != "$id" ] && ver="${spec#*@}"
  [ -n "$id" ] || die '模组 id 不能为空'
  merged="$(module_index_merged_dev 0)" || exit $?
  entry="$(module_pick_entry "$merged" "$id" "$ver")" || die "索引里没有模组：$spec"
  kind="$(printf '%s' "$entry" | jq -r '.kind // "exec"')"
  url="$(printf '%s' "$entry" | jq -r '.url // empty')"
  sha="$(printf '%s' "$entry" | jq -r '.sha256 // empty')"
  size="$(printf '%s' "$entry" | jq -r '.size // empty')"
  rdshreq="$(printf '%s' "$entry" | jq -r '.rdsh // empty')"
  dshreq="$(printf '%s' "$entry" | jq -r '.dsh // empty')"
  summary="$(printf '%s' "$entry" | jq -r '.summary // ""')"
  ver="$(printf '%s' "$entry" | jq -r '.version')"

  [ "$kind" = "exec" ] || die "网络模组 $id 的 kind=$kind；本规范只允许把 exec 模组装进主进程之外（shell 模组随 rdsh 分发）"
  [ -n "$url" ] || die "索引条目 $id@$ver 缺 url"
  [ -n "$sha" ] || die "索引条目 $id@$ver 缺 sha256（拒绝无校验下载）"
  case "$url" in
    https://*|file://*) : ;;
    http://*) [ "${RDSH_MODULE_ALLOW_HTTP:-0}" = "1" ] || die '拒绝明文 http 下载；确需请设 RDSH_MODULE_ALLOW_HTTP=1' ;;
    *) die "不支持的 url：$url" ;;
  esac
  if [ -n "$rdshreq" ] && ! version_in_range "$RDSH_VERSION" "$rdshreq"; then
    die "模组 $id 要求 rdsh $rdshreq，本机 $RDSH_VERSION → 不安装"
  fi
  if [ "$(uname -s | tr '[:upper:]' '[:lower:]')" = "linux" ] && [ "$(printf '%s' "$entry" | jq -r '.os // "linux"')" != "linux" ] && [ "$(printf '%s' "$entry" | jq -r '.os // "linux"')" != "*" ]; then
    die "模组 $id 声明的平台是 $(printf '%s' "$entry" | jq -r '.os')"
  fi

  local dest="$RDSH_MODULE_LOCAL/$id/$ver"
  printf '计划安装：%s@%s（%s）\n' "$id" "$ver" "$kind"
  printf '  来源：%s\n  sha256：%s\n  落点：%s\n  rdsh：%s  dsh：%s\n  简介：%s\n' \
    "$url" "$sha" "$dest" "${rdshreq:--}" "${dshreq:--}" "$summary"
  if [ "$dry" = "1" ]; then
    printf '（dry-run；去掉 --dry-run 才下载安装）\n'; return 0
  fi
  (
    local tmp; tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
    printf '[rdsh] 下载 %s\n' "$url"
    module_fetch_url "$url" "$tmp/download" || die "下载失败：$url"
    local actual; actual="$(sha256sum "$tmp/download" | cut -d' ' -f1)"
    [ "$actual" = "$sha" ] || die "sha256 不匹配！期望 $sha，实际 $actual → 已拒绝安装"
    if [ -n "$size" ] && [ "$(stat -c %s "$tmp/download")" != "$size" ]; then
      die "大小不匹配：索引 $size，实际 $(stat -c %s "$tmp/download")"
    fi
    if [ -e "$dest" ]; then
      [ "$force" = "1" ] || die "目标已存在：$dest（要覆盖加 --force；旧目录会进回收站）"
      trash_mv --label "module-$id" --reason "rdsh module install --force 覆盖 $id@$ver" "$dest" >/dev/null
    fi
    local base; base="$(basename "${url%%\?*}")"; [ -n "$base" ] || base="module"
    mkdir -p "$dest/bin"
    cp -f "$tmp/download" "$dest/bin/$base" && chmod +x "$dest/bin/$base" || die "写入失败：$dest"
    jq -n --argjson e "$entry" --arg bin "$dest/bin/$base" --arg at "$(date -Is)" \
      '$e + {bin:$bin, installed_at:$at, installed_by:"rdsh-module"}' > "$dest/module.json" \
      || die "写 module.json 失败"
    ln -sfn "$ver" "$RDSH_MODULE_LOCAL/$id/current"
    printf '[rdsh] 已安装：%s@%s → %s\n' "$id" "$ver" "$dest"
    printf '  用 `rdsh %s` 调用；`rdsh module check` 校验。\n' "$(jq -r '.commands[0] // "<命令>"' "$dest/module.json")"
  )
}

cmd_module_remove() {
  local id="${1:-}" yes=0 a dry=1 dir
  shift || true
  for a in "$@"; do case "$a" in --yes|-y) yes=1; dry=0 ;; --dry-run|-n) dry=1 ;; *) die "未知参数：$a" ;; esac; done
  [ -n "$id" ] || die '用法: rdsh module remove <id> [--dry-run] [--yes]'
  dir="$RDSH_MODULE_LOCAL/$id"
  [ -e "$dir" ] || die "没有安装这个外部模组：$id"
  printf '计划移除：%s\n' "$dir"
  if [ "$dry" = "1" ]; then printf '（dry-run；--yes 才移进回收站）\n'; return 0; fi
  trash_mv --label "module-$id" --reason "rdsh module remove $id" "$dir"
  printf '[rdsh] 已移入回收站（可 rdsh trash ls / restore 找回）\n'
}

cmd_module_check() {
  local deep=0 a err=0 n=0 f
  for a in "$@"; do case "$a" in --deep) deep=1 ;; *) die "未知参数：$a" ;; esac; done
  command -v jq >/dev/null 2>&1 || die 'jq 是依赖项（module check 用它读清单）'
  printf '[module-check] 外部模组目录：%s\n' "$RDSH_MODULE_LOCAL"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    n=$((n+1))
    local id ver iface bin sha deps dep
    id="$(jq -r '.id // empty' "$f")"; ver="$(jq -r '.version // empty' "$f")"
    iface="$(jq -r '.iface // 1' "$f")"; bin="$(jq -r '.bin // empty' "$f")"
    sha="$(jq -r '.sha256 // empty' "$f")"
    printf '  %-18s %-10s ' "$id" "$ver"
    if [ -z "$id" ] || [ -z "$bin" ] || [ ! -x "$bin" ]; then
      printf 'ERROR 清单缺 id/bin 或不可执行\n'; err=2; continue
    fi
    local actual; actual="$(sha256sum "$bin" | cut -d' ' -f1)"
    if [ -n "$sha" ] && [ "$actual" != "$sha" ]; then printf 'ERROR 哈希不符\n'; err=2; continue; fi
    if [ "$iface" != "$RDSH_EXEC_IFACE" ]; then printf 'ERROR iface=%s\n' "$iface"; err=2; continue; fi
    deps="$(jq -r '.deps[]? // empty' "$f")"
    local missing=""
    for dep in $deps; do command -v "$dep" >/dev/null 2>&1 || missing="$missing $dep"; done
    if [ -n "$missing" ]; then printf 'WARN 缺依赖:%s\n' "$missing"; [ "$err" = 0 ] && err=1; continue; fi
    if [ "$deep" = "1" ]; then
      local out; out="$("$bin" --manifest 2>&1)" || { printf 'ERROR --manifest 失败\n'; err=2; continue; }
      [ -n "$out" ] || { printf 'ERROR --manifest 无输出\n'; err=2; continue; }
    fi
    printf 'OK\n'
  done < <(find -L "$RDSH_MODULE_LOCAL" -mindepth 3 -maxdepth 3 -name module.json -path '*/current/*' 2>/dev/null | sort)
  if [ "$n" -eq 0 ]; then
    printf '[module-check] 检查了 0 个外部模组（不是通过）\n'
    return 0
  fi
  if [ "$err" = 0 ]; then printf '[module-check] 结论：%s 个外部模组通过\n' "$n"; return 0
  else printf '[module-check] 结论：%s 个外部模组有发现（见上）\n' "$n" >&2; return "$err"; fi
}

cmd_module_usage() { cat <<'USAGE'
rdsh module —— 模组管理（规范 v2）

用法:
  rdsh module list                       列内置/已安装外部模组与索引源
  rdsh index [--refresh] [--json] [N|-n N|-a]
  rdsh module index [--refresh] [--json] [N|-n N|-a]
                                         列网络索引里的可安装外部模组（默认最近 20 个）
  rdsh search <关键词> [-n N|-a]
  rdsh module search <关键词> [-n N|-a]
                                         搜索引（默认最近 20 个）
  rdsh module sources                    列索引源（多源按顺序合并）
  rdsh module install <id>[@版本] [--dry-run] [--force]
                                         安装外部模组；默认直接安装，--dry-run 只出计划
  rdsh module remove <id> [--dry-run] [--yes]
                                         移除（整体进回收站）
  rdsh module check [--deep]             校验已安装外部模组（哈希/接口/依赖）

约定:
  * 网络模组只允许 kind=exec：独立进程，不 source 进主进程；shell 模组只随 rdsh 分发。
  * 安装必须带 sha256；哈希不符直接拒绝。默认直接安装；--dry-run 只出计划。
  * 索引源：RDSH_MODULE_INDEXES="url1 url2" 或 ~/.config/rdsh/module-sources（每行一个 URL）。
USAGE
}

cmd_module() {
  local sub="${1:-}"; shift || true
  case "$sub" in
    list|ls) cmd_module_list ;;
    index) cmd_module_index "$@" ;;
    search|find) cmd_module_search "$@" ;;
    sources|source) cmd_module_sources ;;
    install|add) cmd_module_install "$@" ;;
    remove|rm|uninstall) cmd_module_remove "$@" ;;
    check|verify) cmd_module_check "$@" ;;
    -h|--help|'') cmd_module_usage ;;
    *) die "用法: rdsh module list|index|search|sources|install|remove|check（--help 看全）" ;;
  esac
}

# 顶层简写：rdsh index / rdsh search
cmd_index() { cmd_module_index "$@"; }
cmd_search() { cmd_module_search "$@"; }
