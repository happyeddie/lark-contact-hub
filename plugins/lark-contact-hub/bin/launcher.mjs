#!/usr/bin/env node
/**
 * Cross-platform MCP launcher for lark-contact-hub (macOS arm64/x64, Windows x64, Linux x64).
 *
 * Resolution order:
 *  1. LARK_CONTACT_HUB_BIN environment variable override
 *  2. Local compiled binary alongside this launcher (./bin/lark-contact-hub[.exe])
 *  3. Bundled platform binary alongside this launcher (./bin/<assetName>)
 *  4. User cache (~/.cache/lark-contact-hub/bin/v<version>/<assetName> or %LOCALAPPDATA%\...)
 *  5. Auto-download matching prebuilt binary from GitHub Releases on first launch
 */

import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const REPO = "levelio/lark-contact-hub";
const __dirname = path.dirname(fileURLToPath(import.meta.url));
const pluginRoot = path.resolve(__dirname, "..");

function readPluginVersion() {
  try {
    const raw = fs.readFileSync(
      path.join(pluginRoot, ".codex-plugin", "plugin.json"),
      "utf8"
    );
    const parsed = JSON.parse(raw);
    if (parsed && typeof parsed.version === "string" && parsed.version.trim()) {
      return parsed.version.trim();
    }
  } catch {
    // ignore
  }
  return "0.1.0";
}

function getAssetName() {
  const { platform, arch } = process;
  if (platform === "darwin") {
    if (arch === "arm64") return "lark-contact-hub-darwin-arm64";
    if (arch === "x64") return "lark-contact-hub-darwin-x64";
  } else if (platform === "win32") {
    // Windows ARM64 runs x64 binaries natively via Prism emulation
    if (arch === "x64" || arch === "arm64") return "lark-contact-hub-windows-x64.exe";
  } else if (platform === "linux") {
    if (arch === "x64") return "lark-contact-hub-linux-x64";
  }
  throw new Error(
    `Unsupported platform/arch: ${platform}/${arch}. Supported: macOS (arm64/x64), Windows (x64/arm64), Linux (x64).`
  );
}

function getCacheDir(version) {
  const base =
    process.platform === "win32"
      ? process.env.LOCALAPPDATA || path.join(os.homedir(), "AppData", "Local")
      : process.env.XDG_CACHE_HOME || path.join(os.homedir(), ".cache");
  return path.join(base, "lark-contact-hub", "bin", `v${version}`);
}

function isExecutableFile(filePath) {
  try {
    return fs.statSync(filePath).isFile();
  } catch {
    return false;
  }
}

async function downloadBinary(version, assetName, destPath) {
  const baseUrl = (
    process.env.LARK_CONTACT_HUB_RELEASE_BASE ||
    `https://github.com/${REPO}/releases/download/v${version}`
  ).replace(/\/+$/, "");
  const url = `${baseUrl}/${assetName}`;

  process.stderr.write(
    `[lark-contact-hub] Downloading ${assetName} (v${version}) from ${url}...\n`
  );

  const res = await fetch(url, {
    redirect: "follow",
    headers: { "User-Agent": `lark-contact-hub-launcher/${version}` },
  });
  if (!res.ok) {
    throw new Error(
      `Failed to download ${url}: HTTP ${res.status} ${res.statusText}`
    );
  }

  const buf = Buffer.from(await res.arrayBuffer());
  if (buf.length < 100_000) {
    throw new Error(
      `Downloaded file from ${url} looks truncated (${buf.length} bytes).`
    );
  }

  fs.mkdirSync(path.dirname(destPath), { recursive: true });
  const tmpPath = `${destPath}.${process.pid}.${Date.now()}.tmp`;
  fs.writeFileSync(tmpPath, buf);
  if (process.platform !== "win32") {
    fs.chmodSync(tmpPath, 0o755);
  }
  try {
    fs.renameSync(tmpPath, destPath);
  } catch (err) {
    try {
      fs.unlinkSync(tmpPath);
    } catch {
      // ignore
    }
    if (!isExecutableFile(destPath)) {
      throw err;
    }
  }
}

async function resolveBinary() {
  const envBin = process.env.LARK_CONTACT_HUB_BIN?.trim();
  if (envBin && isExecutableFile(envBin)) {
    return envBin;
  }

  const localName =
    process.platform === "win32" ? "lark-contact-hub.exe" : "lark-contact-hub";
  const localBin = path.join(__dirname, localName);
  if (isExecutableFile(localBin)) {
    return localBin;
  }

  const assetName = getAssetName();
  const bundledBin = path.join(__dirname, assetName);
  if (isExecutableFile(bundledBin)) {
    return bundledBin;
  }

  const version = readPluginVersion();
  const cachedBin = path.join(getCacheDir(version), assetName);
  if (isExecutableFile(cachedBin)) {
    return cachedBin;
  }

  await downloadBinary(version, assetName, cachedBin);
  return cachedBin;
}

async function main() {
  const binPath = await resolveBinary();
  const child = spawn(binPath, process.argv.slice(2), {
    stdio: "inherit",
    windowsHide: true,
  });

  const forwardSignal = (sig) => {
    if (!child.killed) {
      try {
        child.kill(sig);
      } catch {
        // ignore
      }
    }
  };
  process.on("SIGINT", () => forwardSignal("SIGINT"));
  process.on("SIGTERM", () => forwardSignal("SIGTERM"));

  child.on("error", (err) => {
    process.stderr.write(
      `[lark-contact-hub] Failed to launch ${binPath}: ${err.message}\n`
    );
    process.exit(1);
  });

  child.on("exit", (code, signal) => {
    if (signal) {
      process.exit(1);
    }
    process.exit(code ?? 0);
  });
}

main().catch((err) => {
  process.stderr.write(`[lark-contact-hub] Launcher error: ${err.message}\n`);
  process.exit(1);
});
