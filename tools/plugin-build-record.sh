#!/usr/bin/env bash
# =============================================================================
# plugin-build-record.sh —— 为插件写构建记录（源码位置/构建时间/校验和）
#
# 背景：plugin-sync 的"谁更新"判断靠 mtime；cp -a 保留时间、手改刷新时间都会误导。
# 本工具在构建结束时写 <plugin>/.build-record.json，plugin-sync 优先比较记录的 builtAt，
# 记录缺失或校验和不符时退回 mtime（并明确提示）。
#
# 用法: bash plugin-build-record.sh <插件目录>
# 输出: <插件目录>/.build-record.json
# 校验和口径与 plugin-sync 的 digest 一致：排除 node_modules/、contracts.json*、.build-record.json
# =============================================================================
set -euo pipefail
case "${1:-}" in
  -h|--help) sed -n '2,/^# =\{20,\}$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
PLUGIN="${1:?用法: plugin-build-record.sh <插件目录>}"
PLUGIN="$(cd "$PLUGIN" && pwd)"
[ -d "$PLUGIN" ] || { echo "插件目录不存在: $PLUGIN" >&2; exit 2; }
checksum="$(cd "$PLUGIN" && find . -type f -not -path './node_modules/*' -not -name 'contracts.json*' -not -name '.build-record.json' -print0 | sort -z | xargs -0 sha256sum 2>/dev/null | sha256sum | cut -c1-12)"
source="src"; [ -d "$PLUGIN/src" ] || source="."
built_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
python3 - "$PLUGIN/.build-record.json" "$(basename "$PLUGIN")" "$source" "$built_at" "$checksum" <<'PY'
import json, sys
p, plugin, source, built_at, checksum = sys.argv[1:6]
d = {
    'schema': 'plugin-build-record/1',
    'plugin': plugin,
    'source': source,
    'builtAt': built_at,
    'checksum': checksum,
}
json.dump(d, open(p, 'w'), ensure_ascii=False, indent=2)
open(p, 'a').write('\n')
PY
echo "build-record: $PLUGIN/.build-record.json (builtAt=$built_at checksum=$checksum)"
