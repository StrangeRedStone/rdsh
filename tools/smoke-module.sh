#!/bin/bash
# =============================================================================
# smoke-module.sh —— rdsh 2.x 模块化：加载器/清单/索引/安装/兼容性
# 用法: bash tools/smoke-module.sh <Rdsh.sh>
# =============================================================================
set -uo pipefail
case "${1:-}" in
  -h|--help) sed -n '2,/^# =\{20,\}$/p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
esac
SRC="${1:?用法: smoke-module.sh <Rdsh.sh>}"
SRC="$(readlink -f "$SRC")"
[ -f "$SRC" ] || { echo "找不到 Rdsh.sh: $SRC" >&2; exit 2; }
[ -d "$(dirname "$SRC")/modules" ] || { echo "缺少 modules/：$(dirname "$SRC")" >&2; exit 2; }

T="$(mktemp -d)"; B="$T/base"
cleanup() { rm -rf "$T"; }
trap cleanup EXIT
mkdir -p "$B/rdsh"
cp -p "$SRC" "$B/rdsh/Rdsh.sh"
cp -a "$(dirname "$SRC")/modules" "$B/rdsh/modules"
for _f in doctor.sh patch-manager.sh scan-secrets.sh plugin-sync.sh; do
  [ -f "$(dirname "$SRC")/$_f" ] && cp -p "$(dirname "$SRC")/$_f" "$B/rdsh/$_f"
done
RD="$B/rdsh/Rdsh.sh"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); printf '  ok   %s\n' "$1"; }
bad() { FAIL=$((FAIL+1)); printf '  FAIL %s\n' "$1"; }
has() { case "$1" in *"$2"*) ok "$3" ;; *) bad "$3（缺：$2）" ;; esac; }

run() { env -u RDSH_MODULE_DIR -u RDSH_MODULE_LOCAL -u RDSH_MODULE_INDEXES \
        RDSH_CONFIG="$B/rdsh-config" RDSH_BASE="$B" RDSH_MODULE_LOCAL="$B/.dsh-suite/modules" \
        RDSH_MODULE_INDEXES="${IDX:-$B/index.json}" bash "$RD" "$@" </dev/null; }

echo '--- 1) 加载器 / 版本 / 帮助 / 自检 ---'
out="$(run version 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" '2.3.6' 'rdsh version 报 2.3.6'
out="$(run help 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" 'rdsh module' 'help 列出 module 命令'
run selfcheck >/dev/null 2>&1 && ok 'selfcheck 通过' || bad 'selfcheck 失败'
has "$(run compat --json 2>/dev/null)" '"rdsh_version"' 'compat --json 输出合法'

echo '--- 1.5) 零检查门：module check 0 个不得报绿 ---'
out="$(run module check 2>&1)"; rc=$?
[ "$rc" = 1 ] && ok 'module check 0 个 rc=1' || bad "module check 0 个 rc=$rc（应 1）"
has "$out" '检查了 0 个外部模组' '明确报 0 个'

echo '--- 2) 索引 / 安装（本地 file:// 源） ---'
EXT="$T/x-hello.sh"
cat > "$EXT" <<'SH'
#!/bin/bash
if [ "$1" = "--manifest" ]; then
  echo 'iface=1'
  echo 'x-hello|hello|-- <参数…>|read||测试用外部模组'
  exit 0
fi
printf 'hello:%s\n' "$*"
SH
chmod +x "$EXT"
SHA="$(sha256sum "$EXT" | cut -d' ' -f1)"
SIZE="$(stat -c %s "$EXT")"
python3 - "$EXT" "$SHA" "$SIZE" "$B/index.json" <<'PY'
import json,sys,os,datetime
ext,sha,size,out=sys.argv[1:]
base={"id":"x-hello","kind":"exec","version":"1.0.0","iface":1,"commands":["hello"],
     "summary":"测试用外部模组","url":"file://"+ext,"sha256":sha,"size":int(size),
     "rdsh":">=2.0.0,<3","dsh":"","os":"linux","deps":["bash"],"trust":"local"}
extra=[dict(base, id="x-extra-a", commands=["extra-a"], summary="窗口测试 A"),
       dict(base, id="x-extra-b", commands=["extra-b"], summary="窗口测试 B")]
d={"schema":1,"name":"smoke","generated":datetime.datetime.now().isoformat(),"modules":[base]+extra}
open(out,'w').write(json.dumps(d,ensure_ascii=False))
PY
out="$(run module index 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" 'x-hello' 'module index 读到本地索引'
out="$(run module index --limit 1 2>&1)"
case "$out" in *'显示 1 / 3 个模组'*) ok 'module index --limit 1（1/3）' ;; *) bad 'module index --limit 1 窗口不对' ;; esac
out="$(run module index --all 2>&1)"
case "$out" in *'显示 3 / 3 个模组'*) ok 'module index --all（3/3）' ;; *) bad 'module index --all 窗口不对' ;; esac
out="$(run index 1 2>&1)"
case "$out" in *'显示 1 / 3 个模组'*) ok 'rdsh index 1 简写（1/3）' ;; *) bad 'rdsh index 1 简写不对' ;; esac
out="$(run search x-hello 2>&1)"
case "$out" in *'x-hello'*) ok 'rdsh search 简写' ;; *) bad 'rdsh search 简写不对' ;; esac
out="$(IDX="$B/index.json $B/index.json" run index -a 2>&1)"
case "$out" in *'显示 3 / 3 个模组'*) ok '多索引源去重（仍 3/3）' ;; *) bad '多索引源出现重复' ;; esac

out="$(run module install x-hello --dry-run 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ ! -e "$B/.dsh-suite/modules/x-hello" ] && ok '--dry-run 不落盘' || bad '--dry-run 竟然落盘'
out="$(run module install x-hello 2>&1)"; rc=$?
[ "$rc" = 0 ] && [ -x "$B/.dsh-suite/modules/x-hello/current/bin/x-hello.sh" ] && ok '默认直接安装，current/bin 可执行' || { bad '安装失败'; printf '%s\n' "$out" | tail -3; }
out="$(run hello a b 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" 'hello:a b' '外部模组命令可派发'
out="$(run module check 2>&1)"; rc=$?
[ "$rc" = 0 ] && has "$out" 'x-hello' 'module check 通过'

echo '--- 3) 负样本：哈希不符 / shell 种类 / 缺模块 ---'
python3 - "$B/index.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p))
d["modules"][0]["sha256"]="0"*64
open(p,'w').write(json.dumps(d,ensure_ascii=False))
PY
out="$(run module install x-hello --yes --force 2>&1)"; rc=$?
if [ "$rc" != 0 ] && case "$out" in *'sha256 不匹配'*) true ;; *) false ;; esac; then
  ok '哈希不符被拒绝'
else
  bad '哈希不符没有被拒绝（rc='"$rc"'）'
fi
python3 - "$B/index.json" <<'PY'
import json,sys
p=sys.argv[1]; d=json.load(open(p))
d["modules"][0]["kind"]="shell"; d["modules"][0]["sha256"]="0"*64
open(p,'w').write(json.dumps(d,ensure_ascii=False))
PY
out="$(run module install x-hello --yes --force 2>&1)"; rc=$?
if [ "$rc" != 0 ] && case "$out" in *'kind=shell'*) true ;; *) false ;; esac; then
  ok '网络 shell 模组被拒绝'
else
  bad '网络 shell 模组没有被拒绝（rc='"$rc"'）'
fi

T2="$T/only"; mkdir -p "$T2"; cp -p "$SRC" "$T2/Rdsh.sh"
out="$(RDSH_BASE="$T2/base" bash "$T2/Rdsh.sh" version 2>&1)"; rc=$?
if [ "$rc" != 0 ] && case "$out" in *'找不到运行时模组'*) true ;; *) false ;; esac; then
  ok '缺 modules/ 时明确报错'
else
  bad '缺 modules/ 时没有明确报错（rc='"$rc"'）'
fi

echo '--- 4) 负样本：清单 iface 不符 ---'
T3="$T/bad"; mkdir -p "$T3"; cp -p "$SRC" "$T3/Rdsh.sh"; cp -a "$(dirname "$SRC")/modules" "$T3/modules"
sed -i 's/^# rdsh-module: iface=2$/# rdsh-module: iface=99/' "$T3/modules/05-host.sh"
out="$(RDSH_BASE="$T3/base" RDSH_MODULE_DIR="$T3/modules" bash "$T3/Rdsh.sh" version 2>&1)"; rc=$?
if [ "$rc" != 0 ] && case "$out" in *'iface=99'*) true ;; *) false ;; esac; then
  ok '清单 iface 不符时拒绝加载'
else
  bad '清单 iface 不符时没有拒绝（rc='"$rc"'）'
fi

echo
printf '结果：%s 通过，%s 失败\n' "$PASS" "$FAIL"
[ "$FAIL" = 0 ]
