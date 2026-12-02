#!/bin/sh
set -eu

# 管理员账户下初始化或重置 XiaoyaLauncher 家长 PIN（生成带盐 PBKDF2-HMAC-SHA256 摘要，
# 写入儿童标准账户只读的 /Library/Application Support/XiaoyaLauncher/parent-auth.json）。
#
# 用法：
#   sudo ./Ops/set-parent-pin.sh
#   ./Ops/set-parent-pin.sh --dir /tmp/xiaoya-admin-test   # 仅本地开发测试用

ADMIN_DIR="/Library/Application Support/XiaoyaLauncher"
if [ "${1:-}" = "--dir" ] && [ -n "${2:-}" ]; then
  ADMIN_DIR="$2"
fi

read_secret() {
  prompt="$1"
  printf "%s" "$prompt" >&2
  if [ -t 0 ]; then
    stty -echo
    trap 'stty echo' EXIT INT TERM
    IFS= read -r val
    stty echo
    trap - EXIT INT TERM
    printf "\n" >&2
  else
    IFS= read -r val
    printf "\n" >&2
  fi
  printf "%s" "$val"
}

PIN1="$(read_secret "请输入新的家长 PIN（至少 6 位）：")"

if [ "${#PIN1}" -lt 6 ]; then
  echo "错误：PIN 长度至少 6 位。" >&2
  exit 1
fi

PIN2="$(read_secret "请再次输入确认：")"

if [ "$PIN1" != "$PIN2" ]; then
  echo "错误：两次输入的 PIN 不一致。" >&2
  exit 1
fi

mkdir -p "$ADMIN_DIR"

XIAOYA_PIN="$PIN1" XIAOYA_ADMIN_DIR="$ADMIN_DIR" python3 - <<'PY'
import base64
import datetime
import hashlib
import json
import os
import pathlib
import secrets

pin = os.environ["XIAOYA_PIN"].encode("utf-8")
admin_dir = pathlib.Path(os.environ["XIAOYA_ADMIN_DIR"])
iterations = 310_000
salt = secrets.token_bytes(16)
dk = hashlib.pbkdf2_hmac("sha256", pin, salt, iterations, dklen=32)

payload = {
    "version": 1,
    "algorithm": "pbkdf2-hmac-sha256",
    "iterations": iterations,
    "saltBase64": base64.b64encode(salt).decode("ascii"),
    "hashBase64": base64.b64encode(dk).decode("ascii"),
    "updatedAt": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
}

target = admin_dir / "parent-auth.json"
tmp = admin_dir / ".parent-auth.json.tmp"
tmp.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
os.chmod(tmp, 0o644)
os.replace(tmp, target)
print(f"已写入家长验证材料：{target}（PBKDF2-HMAC-SHA256, {iterations} iterations）")
PY

if [ "$ADMIN_DIR" = "/Library/Application Support/XiaoyaLauncher" ]; then
  chmod 755 "$ADMIN_DIR"
  chmod 644 "$ADMIN_DIR/parent-auth.json"
fi
