#!/usr/bin/env node
import { createHash, createPrivateKey, createPublicKey, generateKeyPairSync, sign, verify } from "node:crypto";
import { chmodSync, createReadStream, existsSync, mkdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";

const ED25519_SPKI_PREFIX = Buffer.from("302a300506032b6570032100", "hex");

function usage() {
  console.error(`Usage:
  node Ops/release-sign.mjs keygen --out <private.pem> [--force-overwrite]
  node Ops/release-sign.mjs pubkey --key <private.pem>
  node Ops/release-sign.mjs sign --zip <path> --version <ver> --build <num> [--min-macos 15.0] [--notes "..."] [--download-path "..."] [--key <private.pem>] [--out <manifest.json>]
  node Ops/release-sign.mjs verify --manifest <manifest.json> --pubkey <base64>`);
  process.exit(2);
}

function parseFlags(argv) {
  const flags = {};
  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (!arg.startsWith("--")) usage();
    const key = arg.slice(2);
    if (key === "force-overwrite") {
      flags[key] = "1";
      continue;
    }
    const val = argv[i + 1];
    if (val === undefined) usage();
    flags[key] = val;
    i++;
  }
  return flags;
}

function rawPublicKeyBase64(publicKeyObj) {
  const spki = publicKeyObj.export({ type: "spki", format: "der" });
  if (spki.length !== ED25519_SPKI_PREFIX.length + 32 || !spki.subarray(0, ED25519_SPKI_PREFIX.length).equals(ED25519_SPKI_PREFIX)) {
    throw new Error("Unexpected Ed25519 SPKI DER format");
  }
  return spki.subarray(ED25519_SPKI_PREFIX.length).toString("base64");
}

function publicKeyFromRawBase64(base64) {
  const raw = Buffer.from(base64.trim(), "base64");
  if (raw.length !== 32) {
    throw new Error(`Expected 32-byte raw Ed25519 public key, got ${raw.length} bytes`);
  }
  const spki = Buffer.concat([ED25519_SPKI_PREFIX, raw]);
  return createPublicKey({ key: spki, format: "der", type: "spki" });
}

export function canonicalReleasePayload({ version, build, sha256, byteSize }) {
  return Buffer.from(
    `xiaoya-launcher-release-v1\n${version}\n${build}\n${String(sha256).toLowerCase()}\n${byteSize}\n`,
    "utf8"
  );
}

async function computeFileSha256(filePath) {
  return new Promise((resolvePromise, reject) => {
    const hash = createHash("sha256");
    const stream = createReadStream(filePath);
    stream.on("data", (chunk) => hash.update(chunk));
    stream.on("error", reject);
    stream.on("end", () => resolvePromise(hash.digest("hex")));
  });
}

async function main() {
  const [cmd, ...rest] = process.argv.slice(2);
  if (!cmd) usage();
  const flags = parseFlags(rest);

  if (cmd === "keygen") {
    const outPath = flags.out ? resolve(flags.out) : null;
    if (!outPath) usage();
    const forceOverwrite = Boolean(flags["force-overwrite"]);
    if (existsSync(outPath) && !forceOverwrite) {
      console.error(
        `Refusing to overwrite existing signing key: ${outPath} (pass --force-overwrite only if intentionally rotating)`
      );
      process.exit(1);
    }
    const { publicKey, privateKey } = generateKeyPairSync("ed25519");
    mkdirSync(dirname(outPath), { recursive: true });
    writeFileSync(outPath, privateKey.export({ type: "pkcs8", format: "pem" }), {
      mode: 0o600,
      flag: forceOverwrite ? "w" : "wx",
    });
    chmodSync(outPath, 0o600);
    const pubBase64 = rawPublicKeyBase64(publicKey);
    console.log(`Private key saved: ${outPath}`);
    console.log(`XIAOYA_UPDATE_PUBLIC_KEY=${pubBase64}`);
    return;
  }

  if (cmd === "pubkey") {
    if (!flags.key) usage();
    const priv = createPrivateKey(readFileSync(resolve(flags.key)));
    const pub = createPublicKey(priv);
    console.log(rawPublicKeyBase64(pub));
    return;
  }

  if (cmd === "sign") {
    const zipPath = flags.zip ? resolve(flags.zip) : null;
    const version = flags.version?.trim();
    const build = Number.parseInt(flags.build ?? "", 10);
    if (!zipPath || !version || !Number.isInteger(build) || build <= 0) usage();

    const byteSize = statSync(zipPath).size;
    const sha256 = await computeFileSha256(zipPath);
    const downloadPath = flags["download-path"] || `launcher-release/${version}-${build}/package`;
    const manifest = {
      available: true,
      version,
      build,
      minimumMacOS: flags["min-macos"] || "15.0",
      mandatory: false,
      releaseNotes: flags.notes || `小芽学习桌面 v${version} (Build ${build})`,
      sha256,
      byteSize,
      downloadPath,
      publishedAt: new Date().toISOString(),
    };

    if (flags.key) {
      const priv = createPrivateKey(readFileSync(resolve(flags.key)));
      const payload = canonicalReleasePayload(manifest);
      manifest.ed25519Signature = sign(null, payload, priv).toString("base64");
    }

    const json = JSON.stringify(manifest, null, 2) + "\n";
    if (flags.out) {
      const outPath = resolve(flags.out);
      mkdirSync(dirname(outPath), { recursive: true });
      writeFileSync(outPath, json, "utf8");
      console.log(`Release manifest written: ${outPath}`);
    } else {
      process.stdout.write(json);
    }
    return;
  }

  if (cmd === "verify") {
    if (!flags.manifest || !flags.pubkey) usage();
    const manifest = JSON.parse(readFileSync(resolve(flags.manifest), "utf8"));
    if (!manifest.ed25519Signature) {
      console.error("Manifest has no ed25519Signature");
      process.exit(1);
    }
    const pub = publicKeyFromRawBase64(flags.pubkey);
    const payload = canonicalReleasePayload(manifest);
    const sig = Buffer.from(manifest.ed25519Signature, "base64");
    const ok = verify(null, payload, pub, sig);
    if (!ok) {
      console.error("Ed25519 signature verification FAILED");
      process.exit(1);
    }
    console.log("Ed25519 signature verification OK");
    return;
  }

  usage();
}

const invokedDirectly = process.argv[1] && resolve(process.argv[1]) === resolve(new URL(import.meta.url).pathname);
if (invokedDirectly) {
  main().catch((err) => {
    console.error(err?.message || err);
    process.exit(1);
  });
}
