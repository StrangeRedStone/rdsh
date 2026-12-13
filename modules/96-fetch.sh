#!/bin/bash
# =============================================================================
# rdsh 模组：fetch — 远端版本列举与拉取
# 由单体 Rdsh.sh 拆分（2026-12-08）。无独立入口，由 Rdsh.sh 载入。
# =============================================================================
# rdsh-module: id=fetch
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=远端版本列举与拉取
# rdsh-module: command=fetch|download|dl:cmd_fetch
# rdsh-module: end

usage_fetch() {
  cat <<'USAGE'
rdsh fetch —— 列举 / 拉取 dsh 版本

用法:
  rdsh fetch [5] [rc|alpha] [选项]     列举远端版本（默认最近 20 个，全部渠道）
  rdsh fetch <版本> [选项]              拉取指定版本

列举:
  rdsh fetch          最近 20 个
  rdsh fetch 5        最近 5 个（纯数字 = 条数）
  rdsh fetch rc       只看 rc；alpha 同理
  rdsh fetch rc 5     只看 rc，最近 5 个
  rdsh fetch -a       全部
选项: -n/--limit N  -a/--all  -r/--rc  -A/--alpha  -l/--list  -R/--refresh（可组合：-ar）

拉取: -t/--tarball | -g/--git | -F/--full | -i/--install | -D/--dry-run | -d/--dir 名字
USAGE
}

remote_tags_git() {  # git 协议列举（备选；某些网络对 git over HTTPS 不友好）
  command -v git >/dev/null || return 1
  timeout "${RDSH_FETCH_TIMEOUT:-60}" git ls-remote --tags --refs "$REMOTE_URL" 2>/tmp/rdsh-ls-remote.err \
    | awk -F/ '{print $NF}' | sed "s|^$TAG_PREFIX||" | sort -V
}
remote_tags_api() {  # GitHub API 列举（首选：一次 HTTPS 请求，比 git 协商轻；未认证限流 60 次/小时）
  command -v curl >/dev/null || return 1
  local url="https://api.github.com/repos/deepseek-ai/deepseek-harness/tags?per_page=100" json out
  json="$(timeout "${RDSH_FETCH_TIMEOUT:-60}" curl -sS --retry 1 --connect-timeout 10 "$url" 2>/dev/null)" || return 1
  [ -n "$json" ] || return 1
  if command -v jq >/dev/null; then
    out="$(printf '%s' "$json" | jq -r '.[].name' 2>/dev/null | sed "s|^$TAG_PREFIX||" | sort -V)"
  else
    out="$(printf '%s' "$json" | grep -oE '"name"[[:space:]]*:[[:space:]]*"[^"]+"' | sed -E 's/.*"([^"]+)"$/\1/' | sed "s|^$TAG_PREFIX||" | sort -V)"
  fi
  [ -n "$out" ] || return 1
  printf '%s\n' "$out"
}
remote_tags() { remote_tags_api || remote_tags_git; }
all_remote_tags() {  # 带 10 分钟磁盘缓存的远端 tag；--refresh 强制刷新
  local cache_dir="${XDG_CACHE_HOME:-$HOME/.cache}/rdsh"
  local cache="$cache_dir/tags-$(printf '%s' "$REMOTE_URL" | md5sum | cut -c1-8)"
  local ttl="${RDSH_TAGS_TTL:-600}" now age=999999
  now=$(date +%s)
  [ -s "$cache" ] && age=$(( now - $(stat -c %Y "$cache" 2>/dev/null || echo 0) ))
  if [ "${REFRESH:-0}" = "1" ] || [ ! -s "$cache" ] || [ "$age" -gt "$ttl" ]; then
    mkdir -p "$cache_dir"
    if remote_tags > "$cache.tmp" 2>/dev/null && [ -s "$cache.tmp" ]; then
      mv "$cache.tmp" "$cache"
    else
      rdsh_trash_quiet "$cache.tmp"
      [ -s "$cache" ] || die "拿不到远端版本列表：网络不通（校园网/公司网对 GitHub 可能不畅）、或 git/curl 不可用。可试 --refresh，或调大 RDSH_FETCH_TIMEOUT"
      warn '远端查询失败，用的是缓存（可能不是最新）'
    fi
  fi
  cat "$cache"
}
cmd_fetch() {
  local list=0 tarball=0 gitmode=1 full=0 do_install=0 dry=0 dirname="" ver=""
  local limit show_all=0 only_alpha=0 only_rc=0 a
  limit="$(rdsh_list_default_limit)"
  # 短参数可组合：-ar / -Ar；-n5 等价 -n 5。只展开已知的无值短旗标，避免误伤 --long。
  local -a _argv=()
  local _a _s _ok _i _ch
  for _a in "$@"; do
    case "$_a" in
      -n[0-9]*) _argv+=("-n" "${_a#-n}") ;;
      -[aArRltgFi][aArRltgFi]*)
        _s="${_a#-}"; _ok=1
        for (( _i=0; _i<${#_s}; _i++ )); do
          _ch="${_s:_i:1}"
          case "$_ch" in a|A|r|R|l|t|g|F|i) _argv+=("-$_ch") ;; *) _ok=0; break ;; esac
        done
        [ "$_ok" = 1 ] || _argv+=("$_a")
        ;;
      *) _argv+=("$_a") ;;
    esac
  done
  set -- "${_argv[@]}"
  while [ $# -gt 0 ]; do
    a="$1"
    case "$a" in
      --list|-l) list=1; shift ;;
      --tarball|-t) tarball=1; gitmode=0; shift ;;
      --git|-g) gitmode=1; tarball=0; shift ;;
      --full|-F) full=1; shift ;;
      --install|-i) do_install=1; shift ;;
      --dry-run|-D) dry=1; shift ;;
      --refresh|-R) REFRESH=1; shift ;;
      --limit|-n)
        [ $# -ge 2 ] || die '--limit 需要数字'
        limit="$2"; shift 2 ;;
      --limit=*) limit="${a#*=}"; shift ;;
      --all|-a) show_all=1; shift ;;
      --rc|-r) only_rc=1; shift ;;
      --alpha|-A) only_alpha=1; shift ;;
      --dir|-d)
        [ $# -ge 2 ] || die '--dir 需要名字'
        dirname="$2"; shift 2 ;;
      --dir=*) dirname="${a#*=}"; shift ;;
      -h|--help) usage_fetch; return 0 ;;
      -*) die "未知选项：$a（用 rdsh fetch --help）" ;;
      *)
        case "$a" in
          rc|RC) only_rc=1; list=1 ;;
          alpha|ALPHA) only_alpha=1; list=1 ;;
          all|ALL) show_all=1; list=1 ;;
          *)
            if [[ "$a" =~ ^[0-9]+$ ]]; then
              limit="$a"; list=1
            else
              ver="$a"; list=0
            fi
            ;;
        esac
        shift ;;
    esac
  done
  [ -n "$ver" ] || list=1
  rdsh_list_check_limit "$limit"
  # 默认全部渠道；只有显式给 -r/-A 才过滤。dsh 目前没有 stable tag，不单列 stable。
  local chmode="all" chlabel="全部"
  if [ "$only_rc" = "1" ] && [ "$only_alpha" = "1" ]; then
    chmode="both"; chlabel="alpha+rc"
  elif [ "$only_rc" = "1" ]; then
    chmode="rc"; chlabel="rc"
  elif [ "$only_alpha" = "1" ]; then
    chmode="alpha"; chlabel="alpha"
  fi

  if [ "$list" = "1" ]; then
    log "远端版本（$REMOTE_URL ｜ tag 前缀 $TAG_PREFIX ｜ ✅ = 本机已有 ｜ 渠道：${chlabel}）："
    # 本机已有版本：按**目录里的 package.json 版本号**判定，不依赖目录命名（历史上带/不带 v 两种都有）
    local localvers="" d v mark
    for d in "$MANAGE_ROOT"/*/; do
      [ -d "$d" ] || continue
      localvers="$localvers $(read_version "${d%/}")"
    done
    local tags filtered total shown n_shown
    tags="$(all_remote_tags | sort -Vr)"
    filtered="$(printf '%s\n' "$tags" | awk -v mode="$chmode" '
      NF == 0 { next }
      mode == "rc"    && $0 !~ /-rc\./    { next }
      mode == "alpha" && $0 !~ /-alpha\./ { next }
      mode == "both"  && $0 !~ /-(alpha|rc)\./ { next }
      { print }')"
    total="$(printf '%s\n' "$filtered" | grep -c . || true)"
    if [ "$show_all" = "1" ]; then
      shown="$filtered"
    else
      shown="$(printf '%s\n' "$filtered" | head -n "$limit")"
    fi
    n_shown="$(printf '%s\n' "$shown" | grep -c . || true)"
    while IFS= read -r v; do
      [ -n "$v" ] || continue
      mark='  '
      case " $localvers " in *" $v "*) mark='✅' ;; esac
      printf '  %s %s\n' "$mark" "$v"
    done <<< "$shown"
    [ -s /tmp/rdsh-ls-remote.err ] && warn "git stderr：$(head -2 /tmp/rdsh-ls-remote.err)"
    rdsh_list_footer "$n_shown" "$total" '版本'
    return 0
  fi

  [ -n "$ver" ] || die '用法: rdsh fetch <版本>（rdsh fetch --help）'
  local tag="$TAG_PREFIX$ver"
  # 本地检查先做：目标已存在就不必联网。
  # 同版本再次 fetch = 同版本共存（B7）：默认目录名撞车时**自动加次号**（max+1，含墓碑，绝不重用）
  local base_name="${dirname:-deepseek-harness-dsh-$ver}"
  local target="$MANAGE_ROOT/$base_name" ord=""
  if [ -e "$target" ]; then
    ord="$(state_next_key "$ver")"; ord="${ord##*-}"
    target="$MANAGE_ROOT/$base_name-$ord"
    warn "同版本已有一份检出 → 本次按次号命名：$(basename "$target")"
    warn "  两份检出**各自独立启动**；次号在 rdsh install 时写入账本，数据 home 会自动分开"
    [ -e "$target" ] && die "目标已存在：$target（改名/移走，或用 --dir 换个名字）"
  fi

  local tags; tags="$(all_remote_tags)"
  if ! printf '%s\n' "$tags" | grep -qx "$ver"; then
    warn "远端没有版本「$ver」，相近的有："
    printf '%s\n' "$tags" | grep -F "$(printf '%s' "$ver" | cut -d. -f1,2)" | tail -5 | sed 's/^/    /'
    die '请用 rdsh fetch --list 选一个'
  fi

  if [ "$dry" = "1" ]; then
    printf '  [dry-run] 方式: %s\n' "$([ "$tarball" = "1" ] && echo '归档 tarball（--tarball，无 .git）' || echo "git clone$([ "$full" = "1" ] && echo '' || echo ' --depth 1') --branch $tag（默认）")"
    printf '  [dry-run] 目标: %s\n' "$target"
    printf '  [dry-run] 之后: rdsh install %s\n' "$ver"
    return 0
  fi

  mkdir -p "$MANAGE_ROOT"
  local tmp="$MANAGE_ROOT/.fetch-$ver-$(date +%Y%m%d-%H%M%S)"
  log "拉取 $tag → $target"
  if [ "$tarball" = "1" ]; then
    local url="https://github.com/deepseek-ai/deepseek-harness/archive/refs/tags/$tag.tar.gz"
    mkdir -p "$tmp"
    log "下载 $url"
    if ! curl -fL --retry 2 --connect-timeout 15 -o "$tmp/src.tar.gz" "$url"; then
      rdsh_trash "$tmp"
      die '下载失败：网络不畅（校园网/公司网对 GitHub 常见）或版本不存在。可重试、去掉 --tarball 改用默认的 git 方式，或调大 RDSH_FETCH_TIMEOUT'
    fi
    if ! tar -xzf "$tmp/src.tar.gz" -C "$tmp"; then rdsh_trash "$tmp"; die '解压失败'; fi
    local inner; inner="$(find "$tmp" -maxdepth 1 -mindepth 1 -type d -name 'deepseek-harness-*' | head -1)"
    [ -n "$inner" ] || { rdsh_trash "$tmp"; die '归档结构与预期不符'; }
    mv "$inner" "$target"
    rdsh_trash_quiet "$tmp"   # 成功路径：静默清理临时目录（不 rm，挪到回收目录）
    warn '注意：归档检出没有 .git —— rdsh patch export 不可用，也无法 git diff/status 对比上游；需要补丁或考古请去掉 --tarball 用默认的 git 方式重拉。'
  else
    local depth=(--depth 1)
    [ "$full" = "1" ] && depth=()
    if ! git clone "${depth[@]}" --branch "$tag" "$REMOTE_URL" "$tmp"; then
      rdsh_trash "$tmp"
      die 'git clone 失败：网络不畅或版本不存在。可重试、改用归档方式 --tarball，或调大 RDSH_FETCH_TIMEOUT'
    fi
    mv "$tmp" "$target"
  fi

  local got; got="$(read_version "$target")"
  if [ "$got" != "$ver" ]; then
    warn "校验不符：目录里的版本号是 $got，期望 $ver（tag 与 package.json 可能不同步）"
  else
    log "校验通过：$target（版本 $got）"
  fi
  # 同版本共存的可见性 + 溯源核对：同版本不同 commit = tag 漂移（值得知道）
  local e_other ekey_other ocommit ncommit
  ncommit="$(state_commit_of "$target")"
  for e_other in "${ENTRIES[@]:-}"; do
    [ -n "$e_other" ] || continue
    [ "$(read_version "$(entry_field "$e_other" 2)")" = "$ver" ] || continue
    [ "$(readlink -f "$(entry_field "$e_other" 2)")" = "$(readlink -f "$target")" ] && continue
    ekey_other="$(entry_key "$e_other")"
    ocommit="$(state_commit_of "$(entry_field "$e_other" 2)")"
    warn "同版本已存在：$ekey_other（$(entry_field "$e_other" 2)）→ 本份将在 install 时分配下一个次号"
    if [ -n "$ncommit" ] && [ -n "$ocommit" ] && [ "$ncommit" != "$ocommit" ]; then
      warn "  ⚠️ 同版本不同 commit：新 $ncommit vs 旧 $ocommit —— tag 可能被重打过，建议核对"
    fi
  done
  log "下一步：rdsh install $ver（pnpm install + build，较慢）"
  if [ "$do_install" = "1" ]; then
    load_map; collect_entries; sort_entries   # 让新检出进入清单
    cmd_install "$ver"
  fi
}

