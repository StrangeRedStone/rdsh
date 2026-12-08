#!/bin/bash
# =============================================================================
# rdsh 模组：host — 转发型能力（附属脚本仍独立维护）
# =============================================================================
# rdsh-module: id=host
# rdsh-module: kind=shell
# rdsh-module: version=2.0.0
# rdsh-module: iface=2
# rdsh-module: summary=转发到附属脚本（doctor/patch/scan/plugins）
# rdsh-module: command=doctor:!doctor.sh
# rdsh-module: command=patch:!patch-manager.sh
# rdsh-module: command=scan|secrets:!scan-secrets.sh
# rdsh-module: command=plugins:!plugin-sync.sh
# rdsh-module: end
