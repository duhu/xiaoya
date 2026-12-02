#!/bin/sh
set -eu

# 初始化或重置存放在管理员维护目录的家长 PIN 验证材料。
# 用法：sudo ./Ops/set-parent-pin.sh
# 开发：./Ops/set-parent-pin.sh --dir /tmp/xiaoya-admin-test

DEFAULT_ADMIN_DIR="/Library/Application Support/XiaoyaLauncher"
ADMIN_DIR="$DEFAULT_ADMIN_DIR"
if [ "$#" -ne 0 ]; then
  if [ "$#" -ne 2 ] || [ "$1" != "--dir" ] || [ -z "$2" ]; then
    echo "用法：$0 [--dir 开发测试目录]" >&2
    exit 2
  fi
  ADMIN_DIR="$2"
fi
if [ "$ADMIN_DIR" = "$DEFAULT_ADMIN_DIR" ] && [ "$(id -u)" -ne 0 ]; then
  echo "错误：请在管理员账户使用 sudo 设置家长 PIN。" >&2
  exit 1
fi

read_secret() {
  printf '%s' "$1" >&2
  if [ -t 0 ]; then
    terminal_state="$(stty -g)"
    trap 'stty "$terminal_state"' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    stty -echo
  fi
  IFS= read -r value
  printf '\n' >&2
  printf '%s' "$value"
}

PIN1="$(read_secret "请输入新的家长 PIN（至少 6 位）：")"
PIN2="$(read_secret "请再次输入确认：")"
if [ "$PIN1" != "$PIN2" ]; then
  echo "错误：两次输入的 PIN 不一致。" >&2
  exit 1
fi

printf '%s' "$PIN1" | python3 -c '
import base64
import datetime
import hashlib
import json
import os
import pathlib
import secrets
import sys
import tempfile

admin_dir = pathlib.Path(sys.argv[1])
pin = sys.stdin.buffer.read()
if len(pin) > 128 or len(pin.decode("utf-8")) < 6:
    sys.exit("错误：PIN 至少 6 个字符，且不得超过 128 字节。")

iterations = 310_000
salt = secrets.token_bytes(16)
digest = hashlib.pbkdf2_hmac("sha256", pin, salt, iterations, dklen=32)
updated_at = datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="milliseconds")
payload = {
    "version": 1,
    "algorithm": "pbkdf2-hmac-sha256",
    "iterations": iterations,
    "saltBase64": base64.b64encode(salt).decode("ascii"),
    "hashBase64": base64.b64encode(digest).decode("ascii"),
    "updatedAt": updated_at.replace("+00:00", "Z"),
}
admin_dir.mkdir(parents=True, exist_ok=True)
target = admin_dir / "parent-auth.json"
with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=admin_dir,
                                 prefix=".parent-auth.", delete=False) as file:
    temporary = pathlib.Path(file.name)
    try:
        file.write(json.dumps(payload, indent=2) + "\n")
        file.close()
        os.chmod(temporary, 0o644)
        os.replace(temporary, target)
    finally:
        temporary.unlink(missing_ok=True)
print(f"已写入家长验证材料：{target}")
' "$ADMIN_DIR"

if [ "$ADMIN_DIR" = "$DEFAULT_ADMIN_DIR" ]; then
  chmod 755 "$ADMIN_DIR"
fi
