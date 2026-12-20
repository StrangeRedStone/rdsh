#!/usr/bin/env bash
# =============================================================================
# smoke-plugin-sync.sh —— plugin-sync 构建记录方向守卫隔离冒烟
#
# 覆盖：
#   * .build-record.json（source/builtAt/checksum）由 helper 写出且 checksum 可校验
#   * 目标构建记录更新 → --sync 跳过（不是只看 mtime）
#   * 权威构建记录更新 → --sync 正常同步
#   * 记录缺失 → 回退 mtime，不误判为构建记录
# 用法: bash smoke-plugin-sync.sh [plugin-sync.sh 路径]
# =============================================================================
set -u
case "${1:-}" in -h|--help) sed -n '2,/^# =\{20,\}$/p' "$0"; exit 0 ;; esac
HERE="$(dirname "$(readlink -f "$0")")"
ROOT="$(dirname "$HERE")"
case "${1:-}" in
  ""|*Rdsh.sh) PS="$ROOT/plugin-sync.sh" ;;
  *) PS="$1" ;;
esac
H="$ROOT/tools/plugin-build-record.sh"
[ -f "$PS" ] || { echo "找不到 plugin-sync.sh: $PS" >&2; exit 2; }
[ -f "$H" ] || { echo "找不到 plugin-build-record.sh: $H" >&2; exit 2; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
B="$T/base"; S="$B/.dsh-suite"
mkdir -p "$S/plugins/demo" "$S/data/1.0/plugins/demo" "$B/rdsh/1.0" "$B/backup" "$B/rdsh/tools"
cp -p "$PS" "$B/rdsh/plugin-sync.sh"
cp -p "$ROOT/tools/lib-roots.sh" "$B/rdsh/tools/lib-roots.sh"
printf '{"version":"1.0"}\n' > "$B/rdsh/1.0/package.json"
printf '{"name":"demo","version":"1.0.0"}\n' > "$S/plugins/demo/package.json"; printf 'A\n' > "$S/plugins/demo/a.txt"
printf '{"name":"demo","version":"1.0.0"}\n' > "$S/data/1.0/plugins/demo/package.json"; printf 'B\n' > "$S/data/1.0/plugins/demo/b.txt"
bash "$H" "$S/plugins/demo" >/dev/null
bash "$H" "$S/data/1.0/plugins/demo" >/dev/null
envv=(RDSH_BASE="$B" RDSH_CONFIG=/nonexistent RDSH_MANAGE_ROOT="$B/rdsh" RDSH_DATA_ROOT="$S/data" RDSH_PLUGIN_ROOT="$S/plugins" RDSH_BACKUP_ROOT="$B/backup" RDSH_SHARED_HOME="$S/shared")
run() { env -u RDSH_BASE -u RDSH_MANAGE_ROOT -u RDSH_DATA_ROOT -u RDSH_BACKUP_ROOT -u RDSH_SHARED_HOME -u RDSH_PLUGIN_ROOT -u RDSH_CONFIG "${envv[@]}" bash "$B/rdsh/plugin-sync.sh" "$@" </dev/null 2>&1; }
PASS=0; FAIL=0; ok(){ PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }; bad(){ FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }; has(){ case "$1" in *"$2"*) ok "$3" ;; *) bad "$3（缺 $2）" ;; esac; }
set_at(){ python3 - "$1/.build-record.json" "$2" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p)); d['builtAt']=sys.argv[2]; json.dump(d,open(p,'w'))
PY
}
echo '--- 1) helper 写出记录 ---'
r="$(cat "$S/plugins/demo/.build-record.json")"; has "$r" '"schema"' '记录有 schema'; has "$r" '"builtAt"' '记录有 builtAt'; has "$r" '"checksum"' '记录有 checksum'
echo '--- 2) 目标记录更新 → 跳过 ---'
set_at "$S/plugins/demo" '2026-03-01T00:00:00Z'; set_at "$S/data/1.0/plugins/demo" '2026-04-01T00:00:00Z'
out="$(run --sync 1.0 --dry-run)"; rc=$?; [ "$rc" = 0 ] && ok 'target newer rc=0' || bad "target newer rc=$rc"; has "$out" '构建记录 builtAt' '按构建记录判定'; has "$out" '跳过' '目标更新时跳过'
echo '--- 3) 权威记录更新 → 同步 ---'
set_at "$S/plugins/demo" '2026-05-01T00:00:00Z'; set_at "$S/data/1.0/plugins/demo" '2026-04-01T00:00:00Z'
out="$(run --sync 1.0 --dry-run)"; rc=$?; [ "$rc" = 0 ] && ok 'authority newer rc=0' || bad "authority newer rc=$rc"; has "$out" '同步 demo' '权威更新时同步'
echo '--- 4) 记录缺失 → 回退 mtime ---'
rm -f "$S/plugins/demo/.build-record.json" "$S/data/1.0/plugins/demo/.build-record.json"
touch -d '2030-01-01 00:00:00' "$S/data/1.0/plugins/demo/b.txt"
out="$(run --sync 1.0 --dry-run)"; rc=$?; [ "$rc" = 0 ] && ok 'no record rc=0' || bad "no record rc=$rc"; case "$out" in *'无有效构建记录'*) ok '明确回退 mtime' ;; *) bad '缺少回退提示' ;; esac
echo; printf '结果：%s 通过，%s 失败\n' "$PASS" "$FAIL"; [ "$FAIL" = 0 ]
