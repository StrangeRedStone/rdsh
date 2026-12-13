#!/bin/bash
# =============================================================================
# smoke-fetch.sh —— 远端版本列举的窗口/渠道规则（不联网）
# 用法: bash tools/smoke-fetch.sh <Rdsh.sh>
# =============================================================================
set -uo pipefail
case "${1:-}" in
  -h|--help) sed -n '2,/^# =\{20,\}$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
SRC="${1:?用法: smoke-fetch.sh <Rdsh.sh>}"
SRC="$(readlink -f "$SRC")"
[ -f "$SRC" ] || { echo "找不到 Rdsh.sh: $SRC" >&2; exit 2; }
[ -d "$(dirname "$SRC")/modules" ] || { echo "缺少 modules/：$(dirname "$SRC")" >&2; exit 2; }

T="$(mktemp -d)"; B="$T/base"
cleanup() { rm -rf "$T"; }
trap cleanup EXIT
mkdir -p "$B/rdsh"
cp -p "$SRC" "$B/rdsh/Rdsh.sh"
cp -a "$(dirname "$SRC")/modules" "$B/rdsh/modules"
RD="$B/rdsh/Rdsh.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }

# 造 50 个 tag：10 个版本 ×（alpha.1/alpha.2/rc.1/rc.2/stable）
REMOTE="file://$T/fake-remote.git"
CACHE_DIR="$T/cache/rdsh"; mkdir -p "$CACHE_DIR"
CACHE="$CACHE_DIR/tags-$(printf '%s' "$REMOTE" | md5sum | cut -c1-8)"
python3 - "$CACHE" <<'PY'
import sys
tags=[]
for i in range(10):
    for ch in ('alpha.1','alpha.2','rc.1','rc.2'):
        tags.append(f'0.2.{i}-{ch}')
    tags.append(f'0.2.{i}')
open(sys.argv[1],'w').write('\n'.join(tags)+'\n')
PY
run() { env -u RDSH_BASE -u RDSH_MANAGE_ROOT -u RDSH_DATA_ROOT -u RDSH_BACKUP_ROOT \
        -u RDSH_SHARED_HOME -u RDSH_RUN_DIR -u RDSH_DEBUG_ROOT -u RDSH_STATE_ROOT \
        -u DSH_LOG_DIR -u DSH_WEB_PORT \
        RDSH_CONFIG="$B/rdsh-config" RDSH_BASE="$B" RDSH_REMOTE="$REMOTE" \
        XDG_CACHE_HOME="$T/cache" RDSH_TAGS_TTL=999999 \
        bash "$RD" "$@" </dev/null; }
versions() { sed -nE 's/^ +(✅ )?([0-9][^ ]*)$/\2/p'; }

echo '--- 1) 默认：最近 20 个，全部渠道 ---'
out="$(run fetch 2>&1)"; rc=$?
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$rc" = 0 ] && [ "$n" = 20 ] && ok 'rdsh fetch 默认 20 条' || bad "默认条数=${n}（期望 20，rc=$rc）"
printf '%s\n' "$out" | versions | grep -q -- '-alpha\.' && printf '%s\n' "$out" | versions | grep -q -- '-rc\.' \
  && ok '默认同时含 alpha 与 rc' || bad '默认缺 alpha 或 rc'
printf '%s\n' "$out" | versions | grep -q -- '^0\.2\.9$' && ok '默认含 stable（全部渠道）' || bad '默认漏了 stable'
case "$out" in *'显示 20 / 50 个版本'*) ok 'footer 报 20/50' ;; *) bad 'footer 未报 20/50' ;; esac

echo '--- 2) 简写 / 渠道 ---'
out="$(run fetch 5 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 5 ] && ok 'fetch 5（纯数字=条数）' || bad "fetch 5 条数=${n}"
out="$(run fetch rc 3 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 3 ] && ! printf '%s\n' "$out" | versions | grep -qv -- '-rc\.' && ok 'fetch rc 3 只出 rc' || bad 'fetch rc 3 不对'
out="$(run fetch alpha 3 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 3 ] && ! printf '%s\n' "$out" | versions | grep -qv -- '-alpha\.' && ok 'fetch alpha 3 只出 alpha' || bad 'fetch alpha 3 不对'

echo '--- 3) 查看更多 / 长选项兼容 ---'
out="$(run fetch -a 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 50 ] && ok 'fetch -a 全部 50 条' || bad "fetch -a 条数=${n}（期望 50）"
out="$(run fetch --list --rc --limit 3 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 3 ] && ok '--list --rc --limit 3 兼容' || bad "--list 长选项条数=${n}"
out="$(run fetch --list --limit=7 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 7 ] && ok '--limit=7' || bad "--limit=7 条数=${n}"
out="$(run fetch -ar 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 20 ] && ok '组合短旗标 -ar（all+rc，20 条）' || bad "组合短旗标条数=${n}"
out="$(run fetch -n5 2>&1)"
n="$(printf '%s\n' "$out" | versions | wc -l)"
[ "$n" = 5 ] && ok '-n5 等价 -n 5' || bad "-n5 条数=${n}"

echo '--- 4) 负样本 / 帮助 ---'
out="$(run fetch --limit 0 2>&1)"; rc=$?
if [ "$rc" != 0 ] && case "$out" in *'必须 >= 1'*) true ;; *) false ;; esac; then
  ok '--limit 0 被拒绝'
else
  bad '--limit 0 没被拒绝'
fi
run fetch --help 2>&1 | grep -q -- '--limit' && ok '--help 提到 --limit' || bad '--help 缺 --limit'

echo
printf '结果：%s 通过，%s 失败\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
