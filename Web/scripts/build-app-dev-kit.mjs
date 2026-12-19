import { execFileSync } from "node:child_process";
import { existsSync } from "node:fs";
import { cp, mkdir, mkdtemp, readFile, rm, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { build } from "vite";

const webRoot = resolve(import.meta.dirname, "..");
const repoRoot = dirname(webRoot);
const sdkRoot = join(webRoot, "packages", "bridge-sdk");
const opsRoot = join(repoRoot, "Ops");
const kitSource = join(opsRoot, "app-dev-kit");
const sdkManifest = JSON.parse(await readFile(join(sdkRoot, "package.json"), "utf8"));
const requestedDestination = process.argv[2];
let destination = resolve(requestedDestination ?? join(repoRoot, "build", "XiaoyaAppKit-" + sdkManifest.version));
const sdkEntry = join(sdkRoot, "src", "index.ts");

await mkdir(dirname(destination), { recursive: true });
try {
  await mkdir(destination);
} catch (error) {
  if (error.code !== "EEXIST" || requestedDestination) throw error;
  destination = await mkdtemp(destination + "-");
}

try {
  const sdkDestination = join(destination, "sdk");
  await build({
    configFile: false,
    publicDir: false,
    build: {
      target: "safari18",
      outDir: sdkDestination,
      emptyOutDir: false,
      minify: false,
      lib: { entry: sdkEntry, formats: ["es"], fileName: () => "bridge-sdk.js" },
    },
  });
  execFileSync(join(webRoot, "node_modules", ".bin", "tsc"), [
    "--strict", "--target", "ES2022", "--module", "preserve",
    "--moduleResolution", "bundler", "--declaration", "--emitDeclarationOnly",
    "--rootDir", repoRoot, "--outDir", join(sdkDestination, "types"), sdkEntry,
  ], { stdio: "inherit" });
  await writeFile(join(sdkDestination, "package.json"), JSON.stringify({
    name: sdkManifest.name,
    version: sdkManifest.version,
    type: "module",
    exports: {
      ".": {
        types: "./types/Web/packages/bridge-sdk/src/index.d.ts",
        default: "./bridge-sdk.js",
      },
    },
  }, null, 2) + "\n");

  const toolsDestination = join(destination, "tools");
  const contractsDestination = join(destination, "contracts");
  await mkdir(toolsDestination);
  await mkdir(contractsDestination);
  const copies = [
    cp(join(kitSource, "README.md"), join(destination, "README.md")),
    cp(join(kitSource, "starter"), join(destination, "starter"), { recursive: true }),
    cp(join(opsRoot, "validate-app.mjs"), join(toolsDestination, "validate-app.mjs")),
    cp(join(opsRoot, "package-app.mjs"), join(toolsDestination, "package-app.mjs")),
    cp(join(repoRoot, "Contracts", "manifest.v1.schema.json"), join(contractsDestination, "manifest.v1.schema.json")),
    cp(join(repoRoot, "Contracts", "bridge.v2.ts"), join(contractsDestination, "bridge.v2.ts")),
  ];
  const hostingGuide = join(repoRoot, "docs", "小芽应用承载规范.md");
  if (existsSync(hostingGuide)) {
    copies.push(cp(hostingGuide, join(destination, "小芽应用承载规范.md")));
  }
  await Promise.all(copies);
  await cp(join(sdkDestination, "bridge-sdk.js"), join(destination, "starter", "bridge-sdk.js"));
  console.log(destination);
} catch (error) {
  await rm(destination, { recursive: true, force: true });
  throw error;
}
