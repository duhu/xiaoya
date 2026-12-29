#!/usr/bin/env python3
"""Unified single-track build, archive, staging, production promotion, and rollback CLI.

Design goals:
- Build & Ed25519-sign ONCE on the designated signing Mac into an immutable release bundle:
    build/releases/v<version>-b<build>/
      ├── release-bundle.json
      ├── XiaoyaLauncher-<version>-universal[-airplay].dmg
      ├── XiaoyaLauncher-<version>-universal[-airplay].zip
      ├── launcher-release.json
      ├── xiaoya-platform-<short_sha>.tar.gz
      └── SHA256SUMS.txt
- Promote the exact verified bundle to Staging (office) first, then to Production (home).
- Always back up remote SQLite online before upgrading backend code, then restart LaunchAgent
  with target XIAOYA_ENV_NAME / XIAOYA_ENV_LABEL, verify /healthz, and register OTA release.
- Pluggable artifact store (NAS over Tailscale / WireGuard / SSH) never blocks staging if offline.
"""

from __future__ import annotations

import argparse
import ast
import datetime as dt
import hashlib
import json
import os
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG_PATH = Path("~/.xiaoya/deploy-targets.json")
EXAMPLE_CONFIG_PATH = REPO_ROOT / "Ops" / "deploy-targets.example.json"

RELEASE_ID_RE = re.compile(r"^v[0-9]+\.[0-9]+\.[0-9]+-b[0-9]+$")
SEMVER_RE = re.compile(r"^[0-9]+\.[0-9]+\.[0-9]+$")
FAMILY_ID_RE = re.compile(r"^[A-Za-z0-9_-]*$")
COMMIT_RE = re.compile(r"^[0-9a-f]{7,40}$")
ENV_NAMES = {"local", "staging", "prod"}


class FlowError(RuntimeError):
    """Expected operational error shown cleanly without a traceback."""


def utc_now_iso() -> str:
    return dt.datetime.now(dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def expand_path(raw: str, *, base: Path = REPO_ROOT) -> Path:
    expanded = os.path.expanduser(raw)
    path = Path(expanded)
    return path if path.is_absolute() else (base / path).resolve()


def run_cmd(
    cmd: list[str],
    *,
    cwd: Path | None = None,
    capture: bool = False,
    check: bool = True,
    stdin_text: str | None = None,
) -> subprocess.CompletedProcess[str]:
    result = subprocess.run(
        cmd,
        cwd=str(cwd) if cwd else None,
        text=True,
        encoding="utf-8",
        errors="replace",
        input=stdin_text,
        capture_output=capture,
    )
    if check and result.returncode != 0:
        detail = ""
        if capture:
            stderr = (result.stderr or "").strip()
            stdout = (result.stdout or "").strip()
            detail = f"\n{stderr or stdout}" if (stderr or stdout) else ""
        raise FlowError(f"命令执行失败（exit {result.returncode}）：{' '.join(cmd)}{detail}")
    return result


def _ssh_override_args(ssh_host: str) -> list[str]:
    raw = os.environ.get("XIAOYA_SSH_HOST_OVERRIDES", "").strip()
    if not raw:
        return []
    for item in raw.split(","):
        alias, sep, target_ip = item.partition("=")
        if sep and alias.strip() == ssh_host and target_ip.strip():
            return ["-o", f"HostName={target_ip.strip()}"]
    return []


def ssh_base(ssh_host: str, timeout: int = 8) -> list[str]:
    return [
        "ssh",
        "-o", "BatchMode=yes",
        "-o", f"ConnectTimeout={timeout}",
        *_ssh_override_args(ssh_host),
        ssh_host,
    ]


def scp_to(local_path: Path, ssh_host: str, remote_path: str, timeout: int = 10) -> None:
    run_cmd([
        "scp",
        "-o", "BatchMode=yes",
        "-o", f"ConnectTimeout={timeout}",
        *_ssh_override_args(ssh_host),
        str(local_path),
        f"{ssh_host}:{remote_path}",
    ])


def load_config(config_arg: str | None) -> tuple[dict[str, Any], Path]:
    path = Path(os.path.expanduser(config_arg)) if config_arg else Path(os.path.expanduser(str(DEFAULT_CONFIG_PATH)))
    if not path.is_file():
        raise FlowError(
            f"未找到部署目标配置文件：{path}\n"
            f"请从模板复制并按实际环境填写（chmod 600）：\n"
            f"  mkdir -p ~/.xiaoya && cp {EXAMPLE_CONFIG_PATH} {path} && chmod 600 {path}"
        )
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise FlowError(f"无法读取配置文件 {path}：{exc}") from exc
    if not isinstance(data, dict) or "targets" not in data:
        raise FlowError(f"配置文件格式无效：{path}")
    return data, path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def read_info_plist_version() -> tuple[str, int, str]:
    info_plist = REPO_ROOT / "App" / "Resources" / "Info.plist"
    if not info_plist.is_file():
        raise FlowError(f"缺少 {info_plist}，请先运行 xcodegen generate。")
    with info_plist.open("rb") as fh:
        plist = plistlib.load(fh)
    version = str(plist.get("CFBundleShortVersionString", "")).strip()
    build_raw = str(plist.get("CFBundleVersion", "")).strip()
    pubkey = str(plist.get("XiaoyaUpdatePublicKey", "")).strip()
    if pubkey.startswith("$("):
        project_yml = (REPO_ROOT / "project.yml").read_text(encoding="utf-8")
        match = re.search(r'XIAOYA_UPDATE_PUBLIC_KEY:\s*"([^"]+)"', project_yml)
        pubkey = match.group(1).strip() if match else ""
    if not SEMVER_RE.fullmatch(version) or not build_raw.isdigit():
        raise FlowError(f"Info.plist 版本号格式异常：version={version!r}, build={build_raw!r}")
    return version, int(build_raw), pubkey


def bump_project_yml(version: str, build: int) -> None:
    if not SEMVER_RE.fullmatch(version):
        raise FlowError(f"版本号必须符合 X.Y.Z 格式：{version!r}")
    if build <= 0:
        raise FlowError(f"Build 必须为正整数：{build!r}")
    project_yml = REPO_ROOT / "project.yml"
    content = project_yml.read_text(encoding="utf-8")
    new_content, count_v = re.subn(
        r'(CFBundleShortVersionString:\s*")[^"]+(")',
        rf'\g<1>{version}\g<2>',
        content,
        count=1,
    )
    new_content, count_b = re.subn(
        r'(CFBundleVersion:\s*")[^"]+(")',
        rf'\g<1>{build}\g<2>',
        new_content,
        count=1,
    )
    if count_v != 1 or count_b != 1:
        raise FlowError("无法在 project.yml 中定位 CFBundleShortVersionString / CFBundleVersion。")
    project_yml.write_text(new_content, encoding="utf-8")
    print(f"==> 已更新 project.yml 版本为 {version} (Build {build})，运行 xcodegen generate")
    run_cmd(["xcodegen", "generate"], cwd=REPO_ROOT)


def verify_signing_key(cfg: dict[str, Any]) -> tuple[Path, str]:
    key_path = expand_path(cfg.get("signingKey", "~/.xiaoya/release-signing.pem"))
    if not key_path.is_file():
        raise FlowError(f"签名私钥不存在：{key_path}（请确认在唯一签名构建机上执行）")
    derived_pubkey = run_cmd(
        ["node", str(REPO_ROOT / "Ops" / "release-sign.mjs"), "pubkey", "--key", str(key_path)],
        capture=True,
    ).stdout.strip()
    pinned_cfg = str(cfg.get("pinnedPublicKey", "")).strip()
    _, _, plist_pubkey = read_info_plist_version()
    if pinned_cfg and derived_pubkey != pinned_cfg:
        raise FlowError(f"私钥公钥 ({derived_pubkey}) 与 deploy-targets.json pinnedPublicKey ({pinned_cfg}) 不一致！")
    if plist_pubkey and derived_pubkey != plist_pubkey:
        raise FlowError(f"私钥公钥 ({derived_pubkey}) 与 App/Resources/Info.plist XiaoyaUpdatePublicKey ({plist_pubkey}) 不一致！")
    return key_path, derived_pubkey


def resolve_code_signing(cfg: dict[str, Any]) -> tuple[str | None, str | None]:
    identity = str(cfg.get("codeSignIdentity", "")).strip()
    team_id = str(cfg.get("codeSignTeamId", "")).strip() or None
    if not identity or identity == "-":
        return None, None
    out = run_cmd(
        ["security", "find-identity", "-v", "-p", "codesigning"],
        capture=True,
    ).stdout
    quoted_identity = f'"{identity}"'
    is_sha1 = bool(re.fullmatch(r"[0-9A-Fa-f]{40}", identity))
    identity_line_re = re.compile(r"^\s*\d+\)\s+([0-9A-Fa-f]{40})\s+")
    matched = False
    for line in out.splitlines():
        m = identity_line_re.match(line)
        if not m:
            continue
        if quoted_identity in line or (is_sha1 and m.group(1).upper() == identity.upper()):
            matched = True
            break
    if not matched:
        raise FlowError(
            f"钥匙串中未找到配置的代码签名证书：{identity!r}\n"
            "请运行 `security find-identity -v -p codesigning` 核对 ~/.xiaoya/deploy-targets.json 中的 codeSignIdentity。"
        )
    return identity, team_id


def detect_platform_schema_version(platform_repo: Path) -> int:
    """Reads MIGRATIONS count from git HEAD so archived tarball and minBackendSchemaVersion always match."""
    src = run_cmd(
        ["git", "show", "HEAD:xiaoya_platform/database.py"],
        cwd=platform_repo,
        capture=True,
    ).stdout
    try:
        tree = ast.parse(src, filename="HEAD:xiaoya_platform/database.py")
    except SyntaxError as exc:
        raise FlowError(f"无法解析 dev-xiaoya-platform HEAD:xiaoya_platform/database.py：{exc}") from None
    for node in tree.body:
        if isinstance(node, ast.Assign):
            for target in node.targets:
                if isinstance(target, ast.Name) and target.id == "MIGRATIONS":
                    if isinstance(node.value, (ast.Tuple, ast.List)):
                        return len(node.value.elts)
        elif isinstance(node, ast.AnnAssign):
            if isinstance(node.target, ast.Name) and node.target.id == "MIGRATIONS":
                if isinstance(node.value, (ast.Tuple, ast.List)):
                    return len(node.value.elts)
    raise FlowError("无法从 dev-xiaoya-platform HEAD:xiaoya_platform/database.py 读取 MIGRATIONS 数量")


def verify_bundle(bundle_dir: Path, expected_pubkey: str | None = None, *, verify_app_binary: bool = False) -> dict[str, Any]:
    meta_path = bundle_dir / "release-bundle.json"
    sums_path = bundle_dir / "SHA256SUMS.txt"
    if not meta_path.is_file():
        raise FlowError(f"发布包缺少 release-bundle.json：{bundle_dir}")
    if not sums_path.is_file():
        raise FlowError(f"发布包缺少 SHA256SUMS.txt：{bundle_dir}")

    meta = json.loads(meta_path.read_text(encoding="utf-8"))
    release_id = str(meta.get("releaseId", ""))
    if not RELEASE_ID_RE.fullmatch(release_id):
        raise FlowError(f"releaseId 格式非法：{release_id!r}")

    print(f"==> 校验发布包完整性：{release_id}")
    run_cmd(["shasum", "-a", "256", "-c", "SHA256SUMS.txt"], cwd=bundle_dir)

    manifest_rel = meta["artifacts"]["manifest"]
    manifest_path = bundle_dir / manifest_rel
    pubkey = expected_pubkey or str(meta.get("pinnedPublicKey", "")).strip()
    if not pubkey:
        raise FlowError("缺少用于验签的 Ed25519 公钥。")
    run_cmd([
        "node",
        str(REPO_ROOT / "Ops" / "release-sign.mjs"),
        "verify",
        "--manifest", str(manifest_path),
        "--pubkey", pubkey,
    ])

    zip_path = bundle_dir / meta["artifacts"]["clientZip"]
    manifest_obj = json.loads(manifest_path.read_text(encoding="utf-8"))
    actual_zip_sha = sha256_file(zip_path)
    if manifest_obj.get("sha256") != actual_zip_sha:
        raise FlowError(
            f"launcher-release.json sha256 与实际 ZIP 不一致：{manifest_obj.get('sha256')} != {actual_zip_sha}"
        )
    client_meta = meta.get("client") or {}
    if manifest_obj.get("version") != client_meta.get("version") or int(manifest_obj.get("build", -1)) != int(client_meta.get("build", -2)):
        raise FlowError(
            f"launcher-release.json 版本与 release-bundle.json 不一致："
            f"{manifest_obj.get('version')}(b{manifest_obj.get('build')}) != "
            f"{client_meta.get('version')}(b{client_meta.get('build')})"
        )

    zip_list = run_cmd(["/usr/bin/unzip", "-Z1", str(zip_path)], capture=True).stdout.splitlines()
    has_app = any(line.split("/", 1)[0] == "XiaoyaLauncher.app" for line in zip_list if line)
    has_extra = any(
        line.split("/", 1)[0] not in ("XiaoyaLauncher.app", "__MACOSX")
        for line in zip_list if line
    )
    if not has_app or has_extra:
        raise FlowError(f"ZIP 顶层结构异常：{zip_path}")

    dmg_path = bundle_dir / meta["artifacts"]["clientDmg"]
    if dmg_path.is_file() and verify_app_binary:
        mount_point = Path(tempfile.mkdtemp(prefix="xiaoya-dmg-verify-"))
        mounted = False
        try:
            run_cmd(["hdiutil", "attach", "-readonly", "-nobrowse", "-mountpoint", str(mount_point), str(dmg_path), "-quiet"])
            mounted = True
            app_in_dmg = mount_point / "XiaoyaLauncher.app"
            if not app_in_dmg.is_dir():
                raise FlowError("DMG 内缺少 XiaoyaLauncher.app")
            apps_link = mount_point / "Applications"
            if not apps_link.is_symlink() or os.readlink(apps_link) != "/Applications":
                raise FlowError("DMG 内缺少指向 /Applications 的快捷方式")
            if list(mount_point.glob("*.command")):
                raise FlowError("DMG 内不应包含 .command 脚本")
            run_cmd(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(app_in_dmg)])
            info_plist = app_in_dmg / "Contents" / "Info.plist"
            with info_plist.open("rb") as fh:
                plist = plistlib.load(fh)
            if plist.get("CFBundleIdentifier") != "cn.pang.xiaoya.launcher":
                raise FlowError(f"Release 包 Bundle ID 异常：{plist.get('CFBundleIdentifier')!r}")
            if plist.get("XiaoyaUpdatePublicKey") != pubkey:
                raise FlowError("DMG 内 App 钉扎公钥与发布公钥不一致！")
            if meta.get("client", {}).get("airplayIncluded"):
                helper = app_in_dmg / "Contents" / "Helpers" / "XiaoyaAirPlayHelper"
                if not helper.is_file():
                    raise FlowError("含 AirPlay 包缺少 Contents/Helpers/XiaoyaAirPlayHelper")
                archs = set(run_cmd(["lipo", "-archs", str(helper)], capture=True).stdout.split())
                if not {"arm64", "x86_64"}.issubset(archs):
                    raise FlowError(f"XiaoyaAirPlayHelper 不是 Universal 二进制：{archs}")
                for legacy in ("Helpers/uxplay", "Frameworks/AirPlay"):
                    if (app_in_dmg / "Contents" / legacy).exists():
                        raise FlowError(f"检测到已废弃的旧版 AirPlay 残留：{legacy}")
        finally:
            if mounted:
                run_cmd(["hdiutil", "detach", str(mount_point), "-quiet"], check=False)
            shutil.rmtree(mount_point, ignore_errors=True)

    print(f"    ✓ SHA-256、Ed25519 签名与包结构全部校验通过（{release_id}）")
    return meta


def promotions_file(cfg: dict[str, Any]) -> Path:
    return expand_path(cfg.get("releasesDir", "build/releases")) / "promotions.json"


def load_promotions(cfg: dict[str, Any]) -> dict[str, Any]:
    path = promotions_file(cfg)
    if not path.is_file():
        return {"schemaVersion": 1, "records": []}
    return json.loads(path.read_text(encoding="utf-8"))


def record_promotion(
    cfg: dict[str, Any],
    *,
    release_id: str,
    target: str,
    action: str,
    backend_commit: str | None,
    schema_version: int | None,
    launcher_registered: bool,
    notes: str = "",
) -> None:
    path = promotions_file(cfg)
    path.parent.mkdir(parents=True, exist_ok=True)
    data = load_promotions(cfg)
    data.setdefault("records", []).append({
        "timestamp": utc_now_iso(),
        "releaseId": release_id,
        "target": target,
        "action": action,
        "backendCommit": backend_commit,
        "schemaVersion": schema_version,
        "launcherRegistered": launcher_registered,
        "notes": notes,
    })
    path.write_text(json.dumps(data, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def has_staging_promotion(cfg: dict[str, Any], release_id: str) -> bool:
    data = load_promotions(cfg)
    return any(
        r.get("releaseId") == release_id and r.get("target") == "staging" and r.get("action") == "promote"
        for r in data.get("records", [])
    )


def sync_artifact_store(cfg: dict[str, Any], release_id: str, *, pull: bool = False, required: bool = False) -> bool:
    store = cfg.get("artifactStore") or {}
    if not store.get("enabled"):
        if required:
            raise FlowError("artifactStore 尚未启用，请在 ~/.xiaoya/deploy-targets.json 中配置后重试。")
        return False
    if store.get("type", "rsync-ssh") != "rsync-ssh":
        raise FlowError(f"暂不支持的 artifactStore 类型：{store.get('type')!r}")

    ssh_host = str(store.get("sshHost", "")).strip()
    remote_root = str(store.get("remoteDir", "")).strip().rstrip("/")
    if not ssh_host or not remote_root:
        raise FlowError("artifactStore 缺少 sshHost 或 remoteDir 配置。")

    releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
    local_bundle = releases_dir / release_id
    remote_bundle = f"{remote_root}/{release_id}"
    rsync_ssh = "ssh -o BatchMode=yes -o ConnectTimeout=8"

    try:
        if pull:
            local_bundle.mkdir(parents=True, exist_ok=True)
            print(f"==> 从产物库拉取 {release_id}：{ssh_host}:{remote_bundle}/")
            run_cmd([
                "rsync", "-avz", "--partial", "-e", rsync_ssh,
                f"{ssh_host}:{remote_bundle}/",
                f"{local_bundle}/",
            ])
        else:
            print(f"==> 归档同步 {release_id} 到产物库：{ssh_host}:{remote_bundle}/")
            run_cmd(ssh_base(ssh_host) + [f"mkdir -p {shlex.quote(remote_bundle)}"])
            run_cmd([
                "rsync", "-avz", "--partial", "--exclude", "*.app/",
                "-e", rsync_ssh,
                f"{local_bundle}/",
                f"{ssh_host}:{remote_bundle}/",
            ])
        print(f"    ✓ 产物库同步完成（{ssh_host}）")
        return True
    except FlowError as exc:
        if required:
            raise
        print(f"    ⚠ 产物库暂时不可达（不阻塞本地与办公预发）：{exc}", file=sys.stderr)
        return False


def cmd_status(cfg: dict[str, Any], cfg_path: Path, _args: argparse.Namespace) -> None:
    print(f"配置文件：{cfg_path}")
    releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
    bundles = sorted(p.name for p in releases_dir.glob("v*-b*") if p.is_dir()) if releases_dir.is_dir() else []
    print(f"本地发布归档（{releases_dir}）：{', '.join(bundles) if bundles else '（暂无，首次运行 build 后生成）'}")

    store = cfg.get("artifactStore") or {}
    if store.get("enabled"):
        host = store.get("sshHost", "")
        probe = run_cmd(ssh_base(host, timeout=4) + ["true"], capture=True, check=False)
        state = "在线" if probe.returncode == 0 else "离线/不可达"
        print(f"产物归档库：{host}:{store.get('remoteDir', '')} [{state}]")
    else:
        print("产物归档库：未启用（可插拔配置，就绪后在 deploy-targets.json 设为 enabled: true）")

    print("\n环境实时状态：")
    for name in ("staging", "prod"):
        target = (cfg.get("targets") or {}).get(name)
        if not target:
            continue
        label = target.get("label", name)
        if not target.get("enabled", True):
            print(f"  - [{name}] {label}：未启用（sshHost={target.get('sshHost', '-')}）")
            continue
        ssh_host = target["sshHost"]
        platform_root = target["platformRoot"]
        data_dir = target["dataDir"]
        health_url = target.get("healthUrl", "http://127.0.0.1:8087/healthz")
        remote_script = f"""
set -eu
cur="$(readlink {shlex.quote(platform_root + '/current')} 2>/dev/null || echo unknown)"
health="$(/usr/bin/curl -fsS --max-time 4 {shlex.quote(health_url)} 2>/dev/null || echo '{{"status":"unreachable"}}')"
latest_rel="$(/usr/bin/python3 - <<'PY' 2>/dev/null || echo '{{}}'
import json, pathlib
root = pathlib.Path({data_dir!r}) / "launcher-releases"
items = []
for p in sorted(root.glob("*/current")):
    try:
        rel_id = p.read_text(encoding="utf-8").strip()
        manifest = p.parent / rel_id / "launcher-release.json"
        if manifest.is_file():
            d = json.loads(manifest.read_text(encoding="utf-8"))
            items.append(f"{{d.get('version')}}(b{{d.get('build')}})")
        elif rel_id:
            items.append(rel_id)
    except Exception:
        pass
print(json.dumps({{"releases": items}}))
PY
)"
printf 'CURRENT=%s\nHEALTH=%s\nLAUNCHER=%s\n' "$cur" "$health" "$latest_rel"
"""
        res = run_cmd(ssh_base(ssh_host, timeout=6) + ["/bin/sh", "-s"], stdin_text=remote_script, capture=True, check=False)
        if res.returncode != 0:
            print(f"  - [{name}] {label} ({ssh_host})：不可达（{(res.stderr or '').strip()}）")
            continue
        parsed: dict[str, str] = {}
        for line in res.stdout.splitlines():
            if "=" in line:
                k, v = line.split("=", 1)
                parsed[k] = v
        health_str = parsed.get("HEALTH", "{}")
        launcher_str = parsed.get("LAUNCHER", "{}")
        try:
            health_obj = json.loads(health_str)
        except json.JSONDecodeError:
            health_obj = {"raw": health_str}
        try:
            launcher_obj = json.loads(launcher_str)
        except json.JSONDecodeError:
            launcher_obj = {}
        env_badge = (health_obj.get("environment") or {}).get("label", "未配置标识")
        schema_v = health_obj.get("schemaVersion", "?")
        rels = ", ".join(launcher_obj.get("releases") or []) or "无"
        print(
            f"  - [{name}] {label} ({ssh_host})：status={health_obj.get('status', '?')} "
            f"| env={env_badge} | schema=v{schema_v} | current={parsed.get('CURRENT', '?')} | OTA={rels}"
        )


def run_prebuild_gates() -> None:
    print("==> [Gate] 运行提交与发版前全量门禁")
    run_cmd(["node", "Ops/lint-repo.mjs"], cwd=REPO_ROOT)
    run_cmd(["swift", "test"], cwd=REPO_ROOT)
    run_cmd(["swift", "test", "--package-path", "Tools/ExamCropPrototype"], cwd=REPO_ROOT)


def cmd_build(cfg: dict[str, Any], _cfg_path: Path, args: argparse.Namespace) -> None:
    if (args.version is None) != (args.build is None):
        raise FlowError("--version 和 --build 必须同时指定，或同时省略以使用当前 project.yml 版本。")
    if args.version is not None:
        bump_project_yml(args.version, args.build)

    key_path, pubkey = verify_signing_key(cfg)
    code_sign_identity, code_sign_team_id = resolve_code_signing(cfg)
    version, build_num, _ = read_info_plist_version()
    release_id = f"v{version}-b{build_num}"
    releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
    bundle_dir = releases_dir / release_id

    if bundle_dir.exists():
        if has_staging_promotion(cfg, release_id):
            raise FlowError(f"发布包 {release_id} 已晋升过预发环境，禁止覆盖；请递增版本号构建新版本。")
        if not args.overwrite_local:
            raise FlowError(f"发布目录已存在：{bundle_dir}（如需重建本地未晋升包，可追加 --overwrite-local）")
        shutil.rmtree(bundle_dir)

    platform_repo = expand_path(cfg.get("platformRepoPath", "../dev-xiaoya-platform"))
    if not (platform_repo / ".git").exists():
        raise FlowError(f"未找到后端仓库：{platform_repo}")

    if not args.allow_dirty_platform:
        dirty = run_cmd(["git", "status", "--porcelain"], cwd=platform_repo, capture=True).stdout.strip()
        if dirty:
            raise FlowError(
                f"后端仓库 {platform_repo} 存在未提交改动，无法生成可追溯的后端归档；"
                "请先提交或显式传入 --allow-dirty-platform。"
            )

    platform_sha = run_cmd(["git", "rev-parse", "--short=7", "HEAD"], cwd=platform_repo, capture=True).stdout.strip()
    platform_full_sha = run_cmd(["git", "rev-parse", "HEAD"], cwd=platform_repo, capture=True).stdout.strip()
    client_sha = run_cmd(["git", "rev-parse", "--short=7", "HEAD"], cwd=REPO_ROOT, capture=True).stdout.strip()
    client_dirty = bool(run_cmd(["git", "status", "--porcelain"], cwd=REPO_ROOT, capture=True).stdout.strip())
    min_schema = detect_platform_schema_version(platform_repo)

    if not args.skip_gates:
        run_prebuild_gates()

    bundle_dir.mkdir(parents=True, exist_ok=True)
    package_cmd = [
        str(REPO_ROOT / "Ops" / "package-release.sh"),
        "--out", str(bundle_dir),
        "--sign-key", str(key_path),
        "--release-notes", args.release_notes,
    ]
    if code_sign_identity:
        package_cmd.extend(["--sign", code_sign_identity])
        if code_sign_team_id:
            package_cmd.extend(["--team-id", code_sign_team_id])
        print(f"==> 使用稳定代码签名证书：{code_sign_identity}" + (f" (Team {code_sign_team_id})" if code_sign_team_id else ""))

    airplay_included = False
    if not args.no_airplay:
        airplay_dir = expand_path(cfg.get("airplayRuntimePath", "build/airplay-runtime-native"))
        if not (airplay_dir / "Helpers" / "XiaoyaAirPlayHelper").is_file():
            raise FlowError(
                f"未找到新版原生 AirPlay 运行库：{airplay_dir}\n"
                "请先运行 ./Ops/build-airplay-runtime.sh build/airplay-runtime-native，或显式传入 --no-airplay。"
            )
        package_cmd.extend(["--airplay-runtime", str(airplay_dir)])
        airplay_included = True

    print(f"==> 构建客户端 Release Universal 安装包与更新包：{release_id}")
    run_cmd(package_cmd, cwd=REPO_ROOT)

    package_name = f"XiaoyaLauncher-{version}-universal" + ("-airplay" if airplay_included else "")
    dmg_name = f"{package_name}.dmg"
    zip_name = f"{package_name}.zip"
    backend_tar_name = f"xiaoya-platform-{platform_sha}.tar.gz"
    backend_tar_path = bundle_dir / backend_tar_name

    print(f"==> 归档后端不可变版本包：{backend_tar_name}（schema v{min_schema}）")
    run_cmd(["git", "archive", "--format=tar.gz", "-o", str(backend_tar_path), "HEAD"], cwd=platform_repo)

    # Remove unpacked staging folder inside bundle_dir so archive stays clean and compact
    unpacked_dir = bundle_dir / package_name
    if unpacked_dir.is_dir():
        shutil.rmtree(unpacked_dir)

    checksum_targets = [dmg_name, zip_name, "launcher-release.json", backend_tar_name]
    sum_lines = [f"{sha256_file(bundle_dir / name)}  {name}" for name in checksum_targets]
    (bundle_dir / "SHA256SUMS.txt").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")

    bundle_meta = {
        "schemaVersion": 1,
        "releaseId": release_id,
        "createdAt": utc_now_iso(),
        "pinnedPublicKey": pubkey,
        "releaseNotes": args.release_notes,
        "client": {
            "version": version,
            "build": build_num,
            "commit": client_sha,
            "dirtyWorkingTree": client_dirty,
            "airplayIncluded": airplay_included,
            "packageName": package_name,
            "codeSignIdentity": code_sign_identity or "adhoc",
            "codeSignTeamId": code_sign_team_id,
        },
        "backend": {
            "commit": platform_sha,
            "fullCommit": platform_full_sha,
            "minBackendSchemaVersion": min_schema,
            "archive": backend_tar_name,
        },
        "artifacts": {
            "clientDmg": dmg_name,
            "clientZip": zip_name,
            "manifest": "launcher-release.json",
            "backendTarball": backend_tar_name,
            "checksums": "SHA256SUMS.txt",
        },
    }
    (bundle_dir / "release-bundle.json").write_text(
        json.dumps(bundle_meta, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )

    verify_bundle(bundle_dir, pubkey, verify_app_binary=True)

    derived_release = REPO_ROOT / "build" / "DerivedData-Release"
    if derived_release.exists():
        print("==> 清理临时构建目录 build/DerivedData-Release")
        shutil.rmtree(derived_release)

    if not args.skip_nas_sync:
        sync_artifact_store(cfg, release_id, pull=False, required=False)

    prune_local(cfg, dry_run=False, deep=False, quiet_if_empty=True)

    print(f"\n✅ 发布包 {release_id} 构建并验收完成：{bundle_dir}")
    print(f"   下一步预发：./Ops/release-flow.sh promote staging {release_id}")


def ensure_local_bundle(cfg: dict[str, Any], release_id: str) -> tuple[Path, dict[str, Any]]:
    if not RELEASE_ID_RE.fullmatch(release_id):
        raise FlowError(f"release-id 格式非法（应如 v1.0.13-b14）：{release_id!r}")
    releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
    bundle_dir = releases_dir / release_id
    if not bundle_dir.is_dir():
        if (cfg.get("artifactStore") or {}).get("enabled"):
            sync_artifact_store(cfg, release_id, pull=True, required=True)
        else:
            raise FlowError(f"本地不存在发布包 {bundle_dir}，且未启用远程产物库。")
    pinned_cfg = str(cfg.get("pinnedPublicKey", "")).strip() or None
    meta = verify_bundle(bundle_dir, pinned_cfg, verify_app_binary=False)
    return bundle_dir, meta


def deploy_backend_to_target(
    target: dict[str, Any],
    bundle_dir: Path,
    meta: dict[str, Any],
    *,
    dry_run: bool = False,
) -> int:
    ssh_host = target["sshHost"]
    platform_root = target["platformRoot"]
    data_dir = target["dataDir"]
    python_bin = target.get("python", "/opt/homebrew/bin/python3.13")
    launch_label = target.get("launchAgentLabel", "cn.pang.xiaoya.platform")
    launch_plist = target["launchAgentPlist"]
    health_url = target.get("healthUrl", "http://127.0.0.1:8087/healthz")
    env_name = str(target.get("envName", "staging")).strip().lower()
    env_label = str(target.get("label", "")).strip()
    if env_name not in ENV_NAMES:
        raise FlowError(f"目标 envName 非法：{env_name!r}")

    backend = meta["backend"]
    commit = str(backend["commit"])
    if not COMMIT_RE.fullmatch(commit):
        raise FlowError(f"后端 commit 格式异常：{commit!r}")
    min_schema = int(backend.get("minBackendSchemaVersion", 1))
    tar_path = bundle_dir / meta["artifacts"]["backendTarball"]
    if not tar_path.is_file():
        raise FlowError(f"缺少后端归档包：{tar_path}")

    release_id = meta["releaseId"]
    print(f"==> [后端] 升级 {target['label']} ({ssh_host}) 到 {commit}（最低 schema v{min_schema}）")
    if dry_run:
        print(f"    [dry-run] 将备份 SQLite、解压 {tar_path.name} -> {platform_root}/releases/{commit}、同步环境标识 ({env_name}/{env_label}) 并重启 LaunchAgent")
        return min_schema

    remote_stage = run_cmd(
        ssh_base(ssh_host) + ["/usr/bin/mktemp -d /tmp/xiaoya-platform-deploy.XXXXXXXX"],
        capture=True,
    ).stdout.strip()
    if not re.fullmatch(r"/tmp/xiaoya-platform-deploy\.[A-Za-z0-9]{8}", remote_stage):
        raise FlowError(f"远端临时目录格式异常：{remote_stage!r}")

    try:
        scp_to(tar_path, ssh_host, f"{remote_stage}/backend.tar.gz")
        remote_header = "\n".join([
            "set -eu",
            "export PYTHONUTF8=1",
            f"STAGE={shlex.quote(remote_stage)}",
            f"PLATFORM_ROOT={shlex.quote(platform_root)}",
            f"DATA_DIR={shlex.quote(data_dir)}",
            f"PYTHON_BIN={shlex.quote(python_bin)}",
            f"LAUNCH_LABEL={shlex.quote(launch_label)}",
            f"LAUNCH_PLIST={shlex.quote(launch_plist)}",
            f"HEALTH_URL={shlex.quote(health_url)}",
            f"COMMIT={shlex.quote(commit)}",
            f"RELEASE_ID={shlex.quote(release_id)}",
            f"ENV_NAME={shlex.quote(env_name)}",
            f"ENV_LABEL={shlex.quote(env_label)}",
            f"MIN_SCHEMA={min_schema}",
            "",
        ])
        remote_body = r"""
mkdir -p "$PLATFORM_ROOT/backups" "$PLATFORM_ROOT/releases"
chmod 700 "$PLATFORM_ROOT/backups" "$PLATFORM_ROOT/releases"

TS="$(date +%Y%m%d-%H%M%S)"
BACKUP_FILE="$PLATFORM_ROOT/backups/platform-${TS}-pre-${RELEASE_ID}.sqlite3"
"$PYTHON_BIN" - "$DATA_DIR/platform.sqlite3" "$BACKUP_FILE" <<'PY'
import os, sqlite3, sys
src_path, dst_path = sys.argv[1], sys.argv[2]
os.umask(0o077)
with sqlite3.connect(src_path) as src, sqlite3.connect(dst_path) as dst:
    src.backup(dst)
os.chmod(dst_path, 0o600)
print(f"    ✓ SQLite 在线备份完成：{dst_path}")
PY

TARGET_DIR="$PLATFORM_ROOT/releases/$COMMIT"
if [ ! -d "$TARGET_DIR" ]; then
  TMP_EXTRACT="$PLATFORM_ROOT/releases/.extract-${COMMIT}-$$"
  rm -rf "$TMP_EXTRACT"
  mkdir -p "$TMP_EXTRACT"
  tar -xzf "$STAGE/backend.tar.gz" -C "$TMP_EXTRACT"
  mv "$TMP_EXTRACT" "$TARGET_DIR"
  echo "    ✓ 已解压后端版本到 $TARGET_DIR"
else
  echo "    ✓ 后端版本目录已存在，直接复用 $TARGET_DIR"
fi

REHEARSAL_DB="$STAGE/rehearsal.sqlite3"
cp "$BACKUP_FILE" "$REHEARSAL_DB"
chmod 600 "$REHEARSAL_DB"
PYTHONPATH="$TARGET_DIR" "$PYTHON_BIN" - "$REHEARSAL_DB" <<'PY'
import sqlite3, sys
from pathlib import Path
from xiaoya_platform import database
db_path = Path(sys.argv[1])
database.migrate(db_path)
with sqlite3.connect(db_path) as conn:
    integrity = [r[0] for r in conn.execute("PRAGMA integrity_check").fetchall()]
    if integrity != ["ok"]:
        raise SystemExit(f"SQLite 预演 integrity_check 失败：{integrity}")
    fk = conn.execute("PRAGMA foreign_key_check").fetchall()
    if fk:
        raise SystemExit(f"SQLite 预演 foreign_key_check 失败：{fk[:5]}")
print("    ✓ SQLite 迁移预演通过（migrate + integrity_check + foreign_key_check）")
PY
rm -f "$REHEARSAL_DB" "${REHEARSAL_DB}-wal" "${REHEARSAL_DB}-shm"

PREV_CURRENT="$(readlink "${PLATFORM_ROOT}/current" 2>/dev/null || true)"
ln -sfn "releases/${COMMIT}" "${PLATFORM_ROOT}/current"

PLIST_CHANGED="$("$PYTHON_BIN" - "$LAUNCH_PLIST" "$ENV_NAME" "$ENV_LABEL" <<'PY'
import os, plistlib, sys
from pathlib import Path
plist_path = Path(sys.argv[1])
env_name, env_label = sys.argv[2], sys.argv[3]
if not plist_path.is_file():
    print("missing")
    sys.exit(0)
with plist_path.open("rb") as fh:
    data = plistlib.load(fh)
env = dict(data.get("EnvironmentVariables") or {})
changed = (env.get("XIAOYA_ENV_NAME") != env_name) or (env.get("XIAOYA_ENV_LABEL") != env_label)
if changed:
    env["XIAOYA_ENV_NAME"] = env_name
    env["XIAOYA_ENV_LABEL"] = env_label
    data["EnvironmentVariables"] = env
    with plist_path.open("wb") as fh:
        plistlib.dump(data, fh)
    os.chmod(plist_path, 0o600)
    print("changed")
else:
    print("unchanged")
PY
)"

UID_NUM="$(id -u)"
if [ -f "$LAUNCH_PLIST" ]; then
  launchctl bootout "gui/${UID_NUM}" "$LAUNCH_PLIST" >/dev/null 2>&1 || true
  sleep 1
  launchctl bootstrap "gui/${UID_NUM}" "$LAUNCH_PLIST"
  if [ "$PLIST_CHANGED" = "changed" ]; then
    echo "    ✓ 已同步 LaunchAgent 环境标识（${ENV_NAME} / ${ENV_LABEL}）并重载服务"
  else
    echo "    ✓ 已重载 LaunchAgent（${LAUNCH_LABEL}）"
  fi
else
  launchctl kickstart -k "gui/${UID_NUM}/${LAUNCH_LABEL}"
  echo "    ✓ 已重启 LaunchAgent（${LAUNCH_LABEL}）"
fi

HEALTH_OUT=""
for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
  if HEALTH_OUT="$(/usr/bin/curl -fsS --max-time 3 "$HEALTH_URL" 2>/dev/null)"; then
    break
  fi
  sleep 1
done
if [ -z "$HEALTH_OUT" ]; then
  echo "健康检查超时：${HEALTH_URL}（原版本：${PREV_CURRENT:-unknown}，SQLite 备份：${BACKUP_FILE}）" >&2
  for errlog in "$PLATFORM_ROOT/logs/stderr.log" "$PLATFORM_ROOT/logs/server-error.log"; do
    if [ -f "$errlog" ]; then
      echo "--- ${errlog} (tail 20) ---" >&2
      tail -n 20 "$errlog" >&2 || true
    fi
  done
  exit 1
fi

"$PYTHON_BIN" - "$HEALTH_OUT" "$MIN_SCHEMA" "$ENV_NAME" <<'PY'
import json, sys
payload = json.loads(sys.argv[1])
min_schema = int(sys.argv[2])
expected_env = sys.argv[3]
if payload.get("status") != "ok":
    raise SystemExit(f"健康检查状态异常：{payload}")
schema_v = int(payload.get("schemaVersion") or 0)
if schema_v < min_schema:
    raise SystemExit(f"数据库 schema 版本过低：v{schema_v} < v{min_schema}")
env = payload.get("environment") or {}
if env.get("name") != expected_env:
    raise SystemExit(f"环境标识未生效：期望 {expected_env!r}，实际 {env!r}")
print(f"HEALTH_SCHEMA={schema_v}")
print(f"    ✓ 健康检查通过：schema=v{schema_v} | env={env.get('label', '?')} ({env.get('name', '?')})")
PY
"""
        remote_script = remote_header + remote_body
        res = run_cmd(ssh_base(ssh_host, timeout=10) + ["/bin/sh", "-s"], stdin_text=remote_script, capture=True)
        schema_v = min_schema
        for line in res.stdout.splitlines():
            if line.startswith("HEALTH_SCHEMA="):
                schema_v = int(line.split("=", 1)[1])
            else:
                print(line)
        return schema_v
    finally:
        run_cmd(ssh_base(ssh_host, timeout=6) + [f"rm -rf {shlex.quote(remote_stage)}"], check=False)


def publish_client_to_target(
    target: dict[str, Any],
    bundle_dir: Path,
    meta: dict[str, Any],
    *,
    dry_run: bool = False,
) -> None:
    ssh_host = target["sshHost"]
    platform_root = target["platformRoot"]
    data_dir = target["dataDir"]
    python_bin = target.get("python", "/opt/homebrew/bin/python3.13")
    family_id = str(target.get("familyId", "")).strip()
    if not FAMILY_ID_RE.fullmatch(family_id):
        raise FlowError(f"familyId 格式非法：{family_id!r}")

    zip_path = bundle_dir / meta["artifacts"]["clientZip"]
    manifest_path = bundle_dir / meta["artifacts"]["manifest"]
    expected_pubkey = str(meta.get("pinnedPublicKey", "")).strip()

    print(f"==> [客户端 OTA] 登记 {meta['releaseId']} 到 {target['label']} ({ssh_host})")
    if dry_run:
        print(f"    [dry-run] 将校验远端公钥并登记 {zip_path.name} + {manifest_path.name}")
        return

    remote_pubkey = run_cmd(
        ssh_base(ssh_host) + [f"cat {shlex.quote(data_dir + '/launcher-releases/ed25519-public-key')}"],
        capture=True,
    ).stdout.strip()
    if expected_pubkey and remote_pubkey != expected_pubkey:
        raise FlowError(
            f"目标后台钉扎公钥与发布包不一致！\n"
            f"  远端：{remote_pubkey}\n"
            f"  本地：{expected_pubkey}"
        )

    remote_stage = run_cmd(
        ssh_base(ssh_host) + ["/usr/bin/mktemp -d /tmp/xiaoya-launcher-release.XXXXXXXX"],
        capture=True,
    ).stdout.strip()
    if not re.fullmatch(r"/tmp/xiaoya-launcher-release\.[A-Za-z0-9]{8}", remote_stage):
        raise FlowError(f"远端临时目录格式异常：{remote_stage!r}")

    try:
        scp_to(zip_path, ssh_host, f"{remote_stage}/package.zip")
        scp_to(manifest_path, ssh_host, f"{remote_stage}/launcher-release.json")
        family_flag = f"--family {shlex.quote(family_id)}" if family_id else ""
        remote_cmd = (
            f"set -eu; "
            f"cd {shlex.quote(platform_root + '/current')}; "
            f"{shlex.quote(python_bin)} -m xiaoya_platform --data-dir {shlex.quote(data_dir)} "
            f"publish-launcher-release --manifest {shlex.quote(remote_stage + '/launcher-release.json')} "
            f"--zip {shlex.quote(remote_stage + '/package.zip')} {family_flag}"
        )
        out = run_cmd(ssh_base(ssh_host, timeout=10) + [remote_cmd], capture=True).stdout.strip()
        if out:
            print(f"    ✓ {out}")
    finally:
        run_cmd(ssh_base(ssh_host, timeout=6) + [f"rm -rf {shlex.quote(remote_stage)}"], check=False)


def cmd_promote(cfg: dict[str, Any], _cfg_path: Path, args: argparse.Namespace) -> None:
    target_name = args.target
    target = (cfg.get("targets") or {}).get(target_name)
    if not target:
        raise FlowError(f"配置中未定义目标环境：{target_name}")
    if not target.get("enabled", True):
        raise FlowError(
            f"目标环境 {target_name}（{target.get('label', target_name)}）当前未启用。\n"
            "请先打通网络/SSH 别名，并在 ~/.xiaoya/deploy-targets.json 中将该目标设为 enabled: true。"
        )
    if args.backend_only and args.client_only:
        raise FlowError("--backend-only 与 --client-only 不能同时指定。")

    bundle_dir, meta = ensure_local_bundle(cfg, args.release_id)

    if target_name == "prod" and target.get("requireStagingFirst", True) and not args.force:
        if not has_staging_promotion(cfg, args.release_id):
            raise FlowError(
                f"防呆拦截：发布包 {args.release_id} 尚未完成办公预发（staging）验证，禁止直接晋升到家庭生产（prod）！\n"
                f"请先执行：./Ops/release-flow.sh promote staging {args.release_id}\n"
                "（如确需应急跳过，可显式追加 --force）"
            )

    schema_v: int | None = None
    if not args.client_only:
        schema_v = deploy_backend_to_target(target, bundle_dir, meta, dry_run=args.dry_run)
    if not args.backend_only:
        publish_client_to_target(target, bundle_dir, meta, dry_run=args.dry_run)

    if not args.dry_run:
        record_promotion(
            cfg,
            release_id=args.release_id,
            target=target_name,
            action="promote",
            backend_commit=None if args.client_only else meta["backend"]["commit"],
            schema_version=schema_v,
            launcher_registered=not args.backend_only,
            notes="forced" if args.force else "",
        )
        prune_remote_target(target_name, target, retention_policy(cfg), dry_run=False, quiet_if_empty=True)
        print(f"\n✅ 已完成晋升：{args.release_id} -> {target['label']} ({target_name})")
        if target_name == "staging":
            print(f"   在办公 Mac 验收通过后，可执行：./Ops/release-flow.sh promote prod {args.release_id}")


def cmd_rollback(cfg: dict[str, Any], _cfg_path: Path, args: argparse.Namespace) -> None:
    target_name = args.target
    target = (cfg.get("targets") or {}).get(target_name)
    if not target or not target.get("enabled", True):
        raise FlowError(f"目标环境 {target_name} 未启用或不存在。")
    if args.backend_only and args.client_only:
        raise FlowError("--backend-only 与 --client-only 不能同时指定。")

    bundle_dir, meta = ensure_local_bundle(cfg, args.release_id)
    schema_v: int | None = None
    if not args.client_only:
        schema_v = deploy_backend_to_target(target, bundle_dir, meta, dry_run=args.dry_run)
    if not args.backend_only:
        publish_client_to_target(target, bundle_dir, meta, dry_run=args.dry_run)

    if not args.dry_run:
        record_promotion(
            cfg,
            release_id=args.release_id,
            target=target_name,
            action="rollback",
            backend_commit=None if args.client_only else meta["backend"]["commit"],
            schema_version=schema_v,
            launcher_registered=not args.backend_only,
        )
        print(f"\n↩️  已回滚 {target['label']} ({target_name}) 到归档版本：{args.release_id}")


def retention_policy(cfg: dict[str, Any]) -> dict[str, int]:
    raw = cfg.get("retention") or {}
    return {
        "keepLocalBundles": max(1, int(raw.get("keepLocalBundles", 3))),
        "keepRemoteReleases": max(1, int(raw.get("keepRemoteReleases", 3))),
        "keepRemoteBackups": max(3, int(raw.get("keepRemoteBackups", 7))),
        "keepRemoteDailyBackups": max(1, int(raw.get("keepRemoteDailyBackups", 7))),
        "keepRemoteOtaPackages": max(1, int(raw.get("keepRemoteOtaPackages", 2))),
    }


def dir_size_bytes(path: Path) -> int:
    if not path.exists():
        return 0
    if path.is_file() or path.is_symlink():
        try:
            return path.lstat().st_size
        except OSError:
            return 0
    total = 0
    for root, _dirs, files in os.walk(path, followlinks=False):
        for fname in files:
            try:
                total += (Path(root) / fname).lstat().st_size
            except OSError:
                pass
    return total


def format_mib(num_bytes: int) -> str:
    if num_bytes >= 1024 * 1024 * 1024:
        return f"{num_bytes / (1024 ** 3):.2f} GiB"
    return f"{num_bytes / (1024 ** 2):.1f} MiB"


def release_sort_key(release_id: str) -> tuple[int, int, int, int]:
    match = re.fullmatch(r"v([0-9]+)\.([0-9]+)\.([0-9]+)-b([0-9]+)", release_id)
    if not match:
        return (0, 0, 0, 0)
    return tuple(int(g) for g in match.groups())  # type: ignore[return-value]


def protected_release_ids(cfg: dict[str, Any]) -> set[str]:
    records = load_promotions(cfg).get("records") or []
    latest: dict[str, str] = {}
    for rec in records:
        tgt = rec.get("target")
        rid = rec.get("releaseId")
        if tgt in ("staging", "prod") and isinstance(rid, str):
            latest[tgt] = rid
    return set(latest.values())


def prune_local(
    cfg: dict[str, Any],
    *,
    dry_run: bool = False,
    deep: bool = False,
    quiet_if_empty: bool = False,
) -> int:
    policy = retention_policy(cfg)
    build_dir = REPO_ROOT / "build"
    releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
    targets_to_remove: list[tuple[Path, str]] = []

    if build_dir.is_dir():
        stale_xcode_dirs = {
            "Debug",
            "Release",
            "EagerLinkingTBDs",
            "ExplicitPrecompiledModules",
            "GeneratedModuleMaps",
            "SharedPrecompiledHeaders",
            "SwiftExplicitPrecompiledModules",
            "XCBuildData",
        }
        for entry in sorted(build_dir.iterdir()):
            name = entry.name
            if name in ("airplay-runtime-native", "release-baselines", "releases"):
                continue
            if name == "DerivedData":
                if deep:
                    targets_to_remove.append((entry, "日常编译缓存（--deep）"))
                continue
            if (
                name.startswith("DerivedData-")
                or name.startswith("tmp")
                or name == "release"
                or name.startswith("release-")
                or name in stale_xcode_dirs
                or name.endswith(".build")
                or name == ".DS_Store"
            ):
                targets_to_remove.append((entry, "历史/临时构建产物"))

    for extra_path, reason in (
        (REPO_ROOT / "Tools" / "ExamCropPrototype" / "build", "ExamCropPrototype 旧构建产物"),
        (REPO_ROOT / "XiaoyaLauncher.xcodeproj" / "-Xcc", "异常模块缓存目录"),
        (releases_dir / ".DS_Store", "Finder 缓存文件"),
    ):
        if extra_path.exists():
            targets_to_remove.append((extra_path, reason))

    if releases_dir.is_dir():
        bundles = sorted(
            (p for p in releases_dir.iterdir() if p.is_dir() and RELEASE_ID_RE.fullmatch(p.name)),
            key=lambda p: release_sort_key(p.name),
            reverse=True,
        )
        protected = protected_release_ids(cfg)
        keep_n = policy["keepLocalBundles"]
        for idx, bundle in enumerate(bundles):
            if idx < keep_n or bundle.name in protected:
                continue
            targets_to_remove.append((bundle, f"超出本地保留数（保留最新 {keep_n} 份）"))

    ops_pycache = REPO_ROOT / "Ops" / "__pycache__"
    if ops_pycache.is_dir():
        targets_to_remove.append((ops_pycache, "Python 字节码缓存"))

    if deep:
        for rel_cache in ("Packages/XiaoyaCore/.build", "Packages/XiaoyaPlatform/.build", "Packages/XiaoyaAI/.build", "Tools/ExamCropPrototype/.build"):
            p = REPO_ROOT / rel_cache
            if p.is_dir():
                targets_to_remove.append((p, "SwiftPM 编译缓存（--deep）"))

    if not targets_to_remove:
        if not quiet_if_empty:
            print("==> [本地清理] 无需清理，build/ 已经很整洁。")
        return 0

    total_bytes = 0
    prefix = "[dry-run] 将清理" if dry_run else "已清理"
    print(f"==> [本地清理]{'（预览模式）' if dry_run else ''}")
    for path, reason in targets_to_remove:
        size = dir_size_bytes(path)
        total_bytes += size
        if not dry_run:
            if path.is_dir() and not path.is_symlink():
                shutil.rmtree(path)
            else:
                path.unlink(missing_ok=True)
        print(f"    ✓ {prefix} {path.relative_to(REPO_ROOT)}（{format_mib(size)}｜{reason}）")
    print(f"    合计{'预计释放' if dry_run else '已释放'}：{format_mib(total_bytes)}")
    return total_bytes


def prune_remote_target(
    target_name: str,
    target: dict[str, Any],
    policy: dict[str, int],
    *,
    dry_run: bool = False,
    quiet_if_empty: bool = False,
) -> None:
    if not target.get("enabled", True):
        return
    ssh_host = target["sshHost"]
    platform_root = target["platformRoot"]
    data_dir = target["dataDir"]
    python_bin = target.get("python", "/opt/homebrew/bin/python3.13")
    label = target.get("label", target_name)

    remote_header = "\n".join([
        "set -eu",
        "export PYTHONUTF8=1",
        f"PLATFORM_ROOT={shlex.quote(platform_root)}",
        f"DATA_DIR={shlex.quote(data_dir)}",
        f"PYTHON_BIN={shlex.quote(python_bin)}",
        f"KEEP_RELEASES={policy['keepRemoteReleases']}",
        f"KEEP_BACKUPS={policy['keepRemoteBackups']}",
        f"KEEP_DAILY_BACKUPS={policy['keepRemoteDailyBackups']}",
        f"KEEP_OTA={policy['keepRemoteOtaPackages']}",
        f"DRY_RUN={'1' if dry_run else '0'}",
        "",
    ])
    remote_body = r"""
"$PYTHON_BIN" - "$PLATFORM_ROOT" "$DATA_DIR" "$KEEP_RELEASES" "$KEEP_BACKUPS" "$KEEP_DAILY_BACKUPS" "$KEEP_OTA" "$DRY_RUN" <<'PY'
import json, os, plistlib, re, shutil, sys
from pathlib import Path

platform_root = Path(sys.argv[1])
data_dir = Path(sys.argv[2])
keep_releases = int(sys.argv[3])
keep_backups = int(sys.argv[4])
keep_daily_backups = int(sys.argv[5])
keep_ota = int(sys.argv[6])
dry_run = sys.argv[7] == "1"

def size_bytes(p: Path) -> int:
    if not p.exists():
        return 0
    if p.is_file() or p.is_symlink():
        try:
            return p.lstat().st_size
        except OSError:
            return 0
    total = 0
    for root, _dirs, files in os.walk(p, followlinks=False):
        for fn in files:
            try:
                total += (Path(root) / fn).lstat().st_size
            except OSError:
                pass
    return total

def remove_entry(p: Path) -> None:
    if dry_run:
        return
    if p.is_dir() and not p.is_symlink():
        shutil.rmtree(p)
    else:
        p.unlink(missing_ok=True)

# 1. Discover ALL protected release dirs (current symlink + every LaunchAgent WorkingDirectory)
protected_dirs: set[Path] = set()
current_link = platform_root / "current"
if current_link.exists():
    protected_dirs.add(current_link.resolve())

launch_agents = Path.home() / "Library" / "LaunchAgents"
if launch_agents.is_dir():
    for plist_file in launch_agents.glob("*.plist"):
        try:
            with plist_file.open("rb") as fh:
                pdata = plistlib.load(fh)
            wd = pdata.get("WorkingDirectory")
            if isinstance(wd, str) and wd:
                wd_path = Path(wd)
                if wd_path.exists():
                    protected_dirs.add(wd_path.resolve())
        except Exception:
            pass

removed: list[tuple[str, int]] = []

# 2. Prune <platformRoot>/releases/*
releases_dir = platform_root / "releases"
if releases_dir.is_dir():
    entries = sorted(
        (p for p in releases_dir.iterdir() if p.is_dir() and not p.name.startswith(".")),
        key=lambda p: p.stat().st_mtime,
        reverse=True,
    )
    non_protected_kept = 0
    for entry in entries:
        resolved = entry.resolve()
        if resolved in protected_dirs:
            continue
        if non_protected_kept < max(0, keep_releases - 1):
            non_protected_kept += 1
            continue
        sz = size_bytes(entry)
        remove_entry(entry)
        removed.append((f"releases/{entry.name}", sz))

# 3. Prune <platformRoot>/backups/*.sqlite3 and legacy *.tar.gz
# Daily scheduled backups (platform-YYYY-MM-DD.sqlite3 / platform-YYYYMMDD.sqlite3)
# are retained in their own bucket so frequent promotions never evict them.
DAILY_BACKUP_RE = re.compile(r"^platform-(\d{4}-\d{2}-\d{2}|\d{8})\.sqlite3$")
backups_dir = platform_root / "backups"
if backups_dir.is_dir():
    daily_backups: list[tuple[str, float, Path]] = []
    release_backups: list[tuple[float, Path]] = []
    for p in backups_dir.iterdir():
        if not p.is_file() or p.name.startswith("."):
            continue
        m = DAILY_BACKUP_RE.fullmatch(p.name)
        if m:
            date_key = m.group(1).replace("-", "")
            daily_backups.append((date_key, p.stat().st_mtime, p))
        elif p.name.endswith((".sqlite3", ".tar.gz")):
            release_backups.append((p.stat().st_mtime, p))

    daily_backups.sort(key=lambda item: (item[0], item[1]), reverse=True)
    release_backups.sort(key=lambda item: item[0], reverse=True)

    removed_backup_paths: set[Path] = set()
    to_remove = [p for _, _, p in daily_backups[keep_daily_backups:]] + [p for _, p in release_backups[keep_backups:]]
    for old_b in to_remove:
        sz = size_bytes(old_b)
        remove_entry(old_b)
        removed.append((f"backups/{old_b.name}", sz))
        removed_backup_paths.add(old_b)
        if old_b.name.endswith(".sqlite3"):
            for suffix in ("-wal", "-shm"):
                sidecar = old_b.with_name(old_b.name + suffix)
                if sidecar.is_file() and sidecar not in removed_backup_paths:
                    s_sz = size_bytes(sidecar)
                    remove_entry(sidecar)
                    removed.append((f"backups/{sidecar.name}", s_sz))
                    removed_backup_paths.add(sidecar)

    # Also clean up orphaned .sqlite3-wal / .sqlite3-shm sidecars whose base .sqlite3 is gone
    for p in sorted(backups_dir.iterdir(), key=lambda x: x.name):
        if not p.is_file() or p.name.startswith(".") or p in removed_backup_paths:
            continue
        if p.name.endswith((".sqlite3-wal", ".sqlite3-shm")):
            base = p.with_name(p.name[:-4])
            if not base.exists() or base in removed_backup_paths:
                s_sz = size_bytes(p)
                remove_entry(p)
                removed.append((f"backups/{p.name}", s_sz))
                removed_backup_paths.add(p)

# 4. Prune <dataDir>/launcher-releases/<family>/*
ota_root = data_dir / "launcher-releases"
if ota_root.is_dir():
    for fam_dir in sorted(p for p in ota_root.iterdir() if p.is_dir() and not p.name.startswith(".")):
        cur_file = fam_dir / "current"
        cur_id = cur_file.read_text(encoding="utf-8").strip() if cur_file.is_file() else ""
        ver_dirs = sorted(
            (p for p in fam_dir.iterdir() if p.is_dir() and not p.name.startswith(".")),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        kept = 0
        for vd in ver_dirs:
            if vd.name == cur_id:
                kept += 1
                continue
            if kept < keep_ota:
                kept += 1
                continue
            sz = size_bytes(vd)
            remove_entry(vd)
            removed.append((f"launcher-releases/.../{vd.name}", sz))

print(json.dumps({
    "removedCount": len(removed),
    "freedBytes": sum(sz for _, sz in removed),
    "items": [[name, sz] for name, sz in removed],
    "protectedCount": len(protected_dirs),
}, ensure_ascii=False))
PY
"""
    res = run_cmd(ssh_base(ssh_host, timeout=10) + ["/bin/sh", "-s"], stdin_text=remote_header + remote_body, capture=True)
    payload = json.loads(res.stdout.strip().splitlines()[-1])
    items = payload.get("items") or []
    freed = int(payload.get("freedBytes") or 0)
    if not items:
        if not quiet_if_empty:
            print(f"==> [远端清理 · {label}] 无需清理（已受保护目录 {payload.get('protectedCount', 0)} 个）。")
        return
    action = "[dry-run] 将清理" if dry_run else "已清理"
    print(f"==> [远端清理 · {label} ({ssh_host})]{'（预览模式）' if dry_run else ''}")
    for name, sz in items:
        print(f"    ✓ {action} {name}（{format_mib(int(sz))}）")
    print(f"    合计{'预计释放' if dry_run else '已释放'}：{format_mib(freed)}（已自动保护活跃服务与 MLX 目录）")


def prune_git_hygiene(cfg: dict[str, Any], *, dry_run: bool = False) -> None:
    platform_repo = expand_path(cfg.get("platformRepoPath", "../dev-xiaoya-platform"))
    repos = [("dev-xiaoya", REPO_ROOT)]
    if (platform_repo / ".git").exists():
        repos.append(("dev-xiaoya-platform", platform_repo))

    print(f"==> [Git 卫生巡检]{'（预览模式）' if dry_run else ''}")
    for repo_name, repo_path in repos:
        if not dry_run:
            run_cmd(["git", "fetch", "--prune"], cwd=repo_path, capture=True, check=False)
        wt_out = run_cmd(["git", "worktree", "list", "--porcelain"], cwd=repo_path, capture=True).stdout
        wt_branches: set[str] = set()
        extra_worktrees: list[str] = []
        cur_wt = ""
        for line in wt_out.splitlines():
            if line.startswith("worktree "):
                cur_wt = line.split(" ", 1)[1].strip()
                if Path(cur_wt).resolve() != repo_path.resolve():
                    extra_worktrees.append(cur_wt)
            elif line.startswith("branch refs/heads/"):
                wt_branches.add(line.removeprefix("branch refs/heads/").strip())

        merged_out = run_cmd(["git", "branch", "--merged", "main", "--format=%(refname:short)"], cwd=repo_path, capture=True).stdout
        all_out = run_cmd(["git", "branch", "--format=%(refname:short)"], cwd=repo_path, capture=True).stdout
        merged = [b.strip() for b in merged_out.splitlines() if b.strip() and b.strip() != "main"]
        all_branches = [b.strip() for b in all_out.splitlines() if b.strip() and b.strip() != "main"]
        unmerged = [b for b in all_branches if b not in merged]

        deleted_any = False
        for br in merged:
            if br in wt_branches:
                continue
            deleted_any = True
            if dry_run:
                print(f"    ✓ [{repo_name}] [dry-run] 将安全删除已合并分支：{br}")
            else:
                run_cmd(["git", "branch", "-d", br], cwd=repo_path, capture=True)
                print(f"    ✓ [{repo_name}] 已删除已合并分支：{br}")
        if not deleted_any:
            print(f"    - [{repo_name}] 无待清理的已合并孤立本地分支")
        if unmerged:
            print(f"    ℹ [{repo_name}] 存在未合并本地分支（已跳过，需人工确认）：{', '.join(unmerged)}")
        if extra_worktrees:
            print(f"    ℹ [{repo_name}] 存在外部 worktree（已跳过，需人工确认）：{len(extra_worktrees)} 个")


def cmd_prune(cfg: dict[str, Any], _cfg_path: Path, args: argparse.Namespace) -> None:
    run_all = not (args.local_only or args.remote_only or args.git_only)
    if run_all or args.local_only:
        prune_local(cfg, dry_run=args.dry_run, deep=args.deep)
    if run_all or args.remote_only:
        policy = retention_policy(cfg)
        for name in ("staging", "prod"):
            target = (cfg.get("targets") or {}).get(name)
            if target and target.get("enabled", True):
                prune_remote_target(name, target, policy, dry_run=args.dry_run)
    if run_all or args.git_only:
        prune_git_hygiene(cfg, dry_run=args.dry_run)


def cmd_sync(cfg: dict[str, Any], _cfg_path: Path, args: argparse.Namespace) -> None:
    if not RELEASE_ID_RE.fullmatch(args.release_id):
        raise FlowError(f"release-id 格式非法：{args.release_id!r}")
    if args.verify_only:
        ensure_local_bundle(cfg, args.release_id)
        return
    sync_artifact_store(cfg, args.release_id, pull=args.pull, required=True)
    if args.pull:
        releases_dir = expand_path(cfg.get("releasesDir", "build/releases"))
        verify_bundle(releases_dir / args.release_id, cfg.get("pinnedPublicKey"), verify_app_binary=False)


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="release-flow.sh",
        description="小芽学习桌面与家庭后台统一发版、归档、预发与生产晋升引擎",
    )
    parser.add_argument("--config", help=f"部署目标配置文件路径（默认 {DEFAULT_CONFIG_PATH}）")
    sub = parser.add_subparsers(dest="command", required=True)

    sub.add_parser("status", help="查看本地发布包、产物归档库与各环境实时状态")

    p_build = sub.add_parser("build", help="一次构建并签名客户端 + 后端联合发布包")
    p_build.add_argument("--release-notes", required=True, help="简明中文更新说明（展示在家长中心更新卡片）")
    p_build.add_argument("--version", help="可选：递增 project.yml 中的 CFBundleShortVersionString（需配对 --build）")
    p_build.add_argument("--build", type=int, help="可选：递增 project.yml 中的整数 CFBundleVersion（需配对 --version）")
    p_build.add_argument("--no-airplay", action="store_true", help="不包含内置零 GStreamer 原生 AirPlay 运行库")
    p_build.add_argument("--skip-gates", action="store_true", help="跳过前置单测门禁（仅在刚跑完门禁时使用）")
    p_build.add_argument("--skip-web-build", action="store_true", help="跳过 Web 重建")
    p_build.add_argument("--skip-nas-sync", action="store_true", help="构建完成后不自动同步产物归档库")
    p_build.add_argument("--overwrite-local", action="store_true", help="允许覆盖本地尚未晋升的同号目录")
    p_build.add_argument("--allow-dirty-platform", action="store_true", help="允许后端仓库存在未提交改动（仍只归档 HEAD）")

    p_sync = sub.add_parser("sync-artifacts", help="将指定发布包推送或拉取自产物归档库（NAS）")
    p_sync.add_argument("release_id", help="发布包编号，例如 v1.0.13-b14")
    p_sync.add_argument("--pull", action="store_true", help="从产物归档库拉取到本地并验签")
    p_sync.add_argument("--verify-only", action="store_true", help="仅校验本地发布包完整性与签名")

    p_promote = sub.add_parser("promote", help="将已验签发布包晋升到 staging（办公预发）或 prod（家庭生产）")
    p_promote.add_argument("target", choices=("staging", "prod"), help="目标环境")
    p_promote.add_argument("release_id", help="发布包编号，例如 v1.0.13-b14")
    p_promote.add_argument("--backend-only", action="store_true", help="仅升级后端服务，不登记客户端 OTA")
    p_promote.add_argument("--client-only", action="store_true", help="仅登记客户端 OTA，不动后端服务")
    p_promote.add_argument("--force", action="store_true", help="跳过「先预发再生产」门禁（仅应急使用）")
    p_promote.add_argument("--dry-run", action="store_true", help="仅模拟打印计划，不执行远端变更")

    p_rollback = sub.add_parser("rollback", help="将目标环境回滚到已归档的指定发布包")
    p_rollback.add_argument("target", choices=("staging", "prod"), help="目标环境")
    p_rollback.add_argument("release_id", help="要回滚到的归档发布包编号")
    p_rollback.add_argument("--backend-only", action="store_true", help="仅回滚后端服务")
    p_rollback.add_argument("--client-only", action="store_true", help="仅回滚客户端 OTA 登记")
    p_rollback.add_argument("--dry-run", action="store_true", help="仅模拟打印计划，不执行远端变更")

    p_prune = sub.add_parser("prune", help="按保留策略清理本地过程产物、远端历史版本/备份/旧 OTA 与已合并 Git 分支")
    p_prune.add_argument("--dry-run", action="store_true", help="仅预览将释放的空间与清单，不执行删除")
    p_prune.add_argument("--deep", action="store_true", help="连同日常编译缓存 build/DerivedData 与 SwiftPM .build 一并清理")
    p_prune.add_argument("--local-only", action="store_true", help="仅清理本地 build/ 与旧归档包")
    p_prune.add_argument("--remote-only", action="store_true", help="仅清理远端 staging/prod 历史版本、备份与旧 OTA")
    p_prune.add_argument("--git-only", action="store_true", help="仅巡检并安全清理已合并的过时 Git 分支")

    return parser


def main() -> int:
    parser = build_parser()
    args = parser.parse_args()
    try:
        cfg, cfg_path = load_config(args.config)
        if args.command == "status":
            cmd_status(cfg, cfg_path, args)
        elif args.command == "build":
            cmd_build(cfg, cfg_path, args)
        elif args.command == "sync-artifacts":
            cmd_sync(cfg, cfg_path, args)
        elif args.command == "promote":
            cmd_promote(cfg, cfg_path, args)
        elif args.command == "rollback":
            cmd_rollback(cfg, cfg_path, args)
        elif args.command == "prune":
            cmd_prune(cfg, cfg_path, args)
    except FlowError as exc:
        print(f"错误：{exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\n已取消。", file=sys.stderr)
        return 130
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
