#!/bin/bash
# =============================================================================
# rdsh 2.x —— 模组化加载器（只做三件事：定位自己、载入运行时、交给派发）
#
# 规范：docs/模块化规范.md
#   * 功能全部在 modules/ 里；本文件不实现任何子命令。
#   * 内置模组（kind=shell）随仓库分发；外部模组（kind=exec）装在
#     $BASE/.dsh-suite/modules/<id>/<ver>/，只 exec、不 source。
#   * 命令 → 模组的映射来自各模组文件头的 `# rdsh-module:` 清单，
#     不维护第二份命令表；`rdsh help` / `rdsh selfcheck` 都从清单生成。
#
# 兼容：1.x 的命令名/别名、环境变量、退出码、plugins.d/ 外部能力接口保持不变。
# 根解析、路径、日志等仍在「运行时模组」modules/00-runtime.sh 中，不在本文件。
# =============================================================================
set -euo pipefail

RDSH_SELF="$(readlink -f -- "${BASH_SOURCE[0]}" 2>/dev/null || printf '%s' "$0")"
RDSH_SELF_DIR="$(cd -- "$(dirname -- "$RDSH_SELF")" && pwd)"
export RDSH_SELF RDSH_SELF_DIR

if [ ! -f "$RDSH_SELF_DIR/modules/00-runtime.sh" ]; then
  printf '[rdsh!] 找不到运行时模组：%s/modules/00-runtime.sh\n' "$RDSH_SELF_DIR" >&2
  printf '  → rdsh 2.x 是模块化布局；请确认 modules/ 随仓库/安装包分发，或用 bootstrap.sh 重装。\n' >&2
  exit 1
fi

# shellcheck source=modules/00-runtime.sh
. "$RDSH_SELF_DIR/modules/00-runtime.sh"

rdsh_boot "$@"
