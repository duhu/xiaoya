import { existsSync } from "node:fs";
import { copyFile, mkdir, mkdtemp, readdir, readFile, rename, rm } from "node:fs/promises";
import { dirname, isAbsolute, join, relative, resolve, sep } from "node:path";
import { build } from "vite";

const webRoot = resolve(import.meta.dirname, "..");
const appsRoot = join(webRoot, "apps");
const dist = join(webRoot, "dist");
const stagingParent = join(webRoot, ".build");

function assetPath(root, name) {
  if (typeof name !== "string") throw new Error("Missing asset path");
  const asset = resolve(root, name);
  const path = relative(root, asset);
  if (isAbsolute(name) || !path || path === ".." || path.startsWith(".." + sep)) {
    throw new Error("Asset path must stay within the app directory: " + name);
  }
  return asset;
}

async function buildPage(root, entry, outDir) {
  const publicPath = join(root, "public");
  await build({
    root,
    base: "./",
    configFile: false,
    publicDir: existsSync(publicPath) ? publicPath : false,
    build: {
      target: "safari18",
      outDir,
      emptyOutDir: true,
      modulePreload: false,
      rolldownOptions: { input: assetPath(root, entry) }
    }
  });
}

await mkdir(stagingParent, { recursive: true });
const staging = await mkdtemp(join(stagingParent, "dist-"));
try {
  await buildPage(join(webRoot, "launcher"), "index.html", join(staging, "Launcher"));
  const stagedApps = join(staging, "Apps");
  await mkdir(stagedApps);
  for (const directory of await readdir(appsRoot, { withFileTypes: true })) {
    if (!directory.isDirectory()) continue;
    const source = join(appsRoot, directory.name);
    const manifestFile = join(source, "manifest.json");
    const manifest = JSON.parse(await readFile(manifestFile, "utf8"));
    const target = join(stagedApps, directory.name);
    if (manifest.entry.kind === "bundled") {
      await buildPage(source, manifest.entry.path, target);
    } else {
      await mkdir(target);
    }
    const targetIcon = assetPath(target, manifest.icon);
    await mkdir(dirname(targetIcon), { recursive: true });
    await copyFile(assetPath(source, manifest.icon), targetIcon);
    await copyFile(manifestFile, join(target, "manifest.json"));
    const adminFile = join(source, "admin.json");
    if (existsSync(adminFile)) await copyFile(adminFile, join(target, "admin.json"));
  }
  await rm(dist, { recursive: true, force: true });
  await rename(staging, dist);
} finally {
  await rm(staging, { recursive: true, force: true });
}
