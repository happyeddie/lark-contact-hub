#!/bin/sh
set -eu

REPO="levelio/lark-contact-hub"
REF="${LARK_CONTACT_HUB_REF:-main}"
MARKETPLACE_NAME="lark-contact-hub"
PLUGIN_NAME="lark-contact-hub"
CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
CONFIG_TOML="$CODEX_HOME/config.toml"

find_codex_cli() {
  if [ "${LARK_CONTACT_HUB_NO_CLI:-}" = "1" ]; then
    return 1
  fi
  if command -v codex >/dev/null 2>&1; then
    command -v codex
    return 0
  fi
  for p in \
    "$HOME/.local/bin/codex" \
    "/opt/homebrew/bin/codex" \
    "/usr/local/bin/codex" \
    "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" \
    "$HOME/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex" \
    "/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex" \
    "$HOME/Applications/Codex.app/Contents/Resources/codex-cli/bin/codex" \
    "/Applications/Codex.app/Contents/Resources/codex" \
    "$HOME/Applications/Codex.app/Contents/Resources/codex"
  do
    if [ -x "$p" ]; then
      printf '%s\n' "$p"
      return 0
    fi
  done
  return 1
}

check_prereqs() {
  if ! command -v node >/dev/null 2>&1; then
    echo "Warning: Node.js 18+ was not found in PATH. Install Node.js so Codex can run the plugin launcher."
  fi
  if ! command -v lark-cli >/dev/null 2>&1; then
    echo "Note: lark-cli not detected yet. Install it with:"
    echo "  npm install -g @larksuite/cli && lark-cli config init --new"
  fi
}

install_via_codex_cli() {
  CODEX_BIN="$1"
  echo "Detected Codex CLI at $CODEX_BIN — installing via native Codex marketplace..."
  mkdir -p "$CODEX_HOME"

  # If a local-path marketplace with the same name exists, remove it before adding GitHub
  if [ -f "$CONFIG_TOML" ] && grep -q 'source_type = "local"' "$CONFIG_TOML" 2>/dev/null; then
    if grep -A3 "^\[marketplaces\.$MARKETPLACE_NAME\]" "$CONFIG_TOML" 2>/dev/null | grep -q 'source_type = "local"'; then
      "$CODEX_BIN" plugin remove "$PLUGIN_NAME@$MARKETPLACE_NAME" >/dev/null 2>&1 || true
      "$CODEX_BIN" plugin marketplace remove "$MARKETPLACE_NAME" >/dev/null 2>&1 || true
    fi
  fi

  if [ -f "$CONFIG_TOML" ] && grep -q "^\[marketplaces\.$MARKETPLACE_NAME\]" "$CONFIG_TOML" 2>/dev/null; then
    if ! "$CODEX_BIN" plugin marketplace upgrade "$MARKETPLACE_NAME"; then
      "$CODEX_BIN" plugin marketplace remove "$MARKETPLACE_NAME" >/dev/null 2>&1 || true
      "$CODEX_BIN" plugin marketplace add "$REPO" --ref "$REF"
    fi
  else
    "$CODEX_BIN" plugin marketplace add "$REPO" --ref "$REF"
  fi
  "$CODEX_BIN" plugin add "$PLUGIN_NAME@$MARKETPLACE_NAME"
}

install_without_codex_cli() {
  echo "Codex CLI not found in PATH — installing directly into $CODEX_HOME (works with Codex / ChatGPT Desktop app)..."

  TMP_DIR=$(mktemp -d 2>/dev/null || mktemp -d -t lark-contact-hub)
  trap 'rm -rf "$TMP_DIR"' EXIT

  TARBALL_URL="https://github.com/$REPO/archive/refs/heads/$REF.tar.gz"
  echo "1/3 Downloading plugin bundle from $TARBALL_URL..."
  curl -fsSL "$TARBALL_URL" -o "$TMP_DIR/repo.tar.gz"
  tar -xzf "$TMP_DIR/repo.tar.gz" -C "$TMP_DIR"

  SRC_ROOT=$(find "$TMP_DIR" -mindepth 1 -maxdepth 1 -type d | head -n 1)
  PLUGIN_SRC="$SRC_ROOT/plugins/$PLUGIN_NAME"
  if [ ! -f "$PLUGIN_SRC/.codex-plugin/plugin.json" ]; then
    echo "Error: plugin.json not found in downloaded archive." >&2
    exit 1
  fi

  if command -v node >/dev/null 2>&1; then
    PLUGIN_VERSION=$(node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).version.trim())' "$PLUGIN_SRC/.codex-plugin/plugin.json")
  elif command -v python3 >/dev/null 2>&1; then
    PLUGIN_VERSION=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"].strip())' "$PLUGIN_SRC/.codex-plugin/plugin.json")
  else
    PLUGIN_VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$PLUGIN_SRC/.codex-plugin/plugin.json" | head -n 1)
  fi

  MP_ROOT="$CODEX_HOME/.tmp/marketplaces/$MARKETPLACE_NAME"
  CACHE_DIR="$CODEX_HOME/plugins/cache/$MARKETPLACE_NAME/$PLUGIN_NAME/$PLUGIN_VERSION"

  echo "2/3 Copying plugin files (v$PLUGIN_VERSION) into Codex cache..."
  rm -rf "$MP_ROOT" "$CODEX_HOME/plugins/cache/$MARKETPLACE_NAME/$PLUGIN_NAME"
  mkdir -p "$MP_ROOT/.agents/plugins" "$MP_ROOT/plugins/$PLUGIN_NAME" "$CACHE_DIR"

  cp "$SRC_ROOT/.agents/plugins/marketplace.json" "$MP_ROOT/.agents/plugins/marketplace.json"
  cp -R "$PLUGIN_SRC/." "$MP_ROOT/plugins/$PLUGIN_NAME/"
  cp -R "$PLUGIN_SRC/." "$CACHE_DIR/"
  chmod +x "$MP_ROOT/plugins/$PLUGIN_NAME/bin/launcher.mjs" "$CACHE_DIR/bin/launcher.mjs"

  echo "3/3 Registering GitHub marketplace & enabling plugin in $CONFIG_TOML..."
  mkdir -p "$CODEX_HOME"
  touch "$CONFIG_TOML"

  if command -v node >/dev/null 2>&1; then
    node - "$CONFIG_TOML" "$MARKETPLACE_NAME" "$PLUGIN_NAME" "https://github.com/$REPO.git" "$REF" <<'JS'
const fs = require("fs");
const [cfgPath, mpName, pluginName, repoUrl, ref] = process.argv.slice(2);
let doc = fs.readFileSync(cfgPath, "utf8");

function upsert(text, header, bodyLines) {
  const lines = text.length ? text.replace(/\r\n/g, "\n").split("\n") : [];
  const out = [];
  let i = 0;
  let replaced = false;
  while (i < lines.length) {
    if (lines[i].trim() === header) {
      replaced = true;
      out.push(header, ...bodyLines);
      i++;
      while (i < lines.length && !/^\s*\[/.test(lines[i])) {
        i++;
      }
      if (i < lines.length) out.push("");
      continue;
    }
    out.push(lines[i]);
    i++;
  }
  if (!replaced) {
    while (out.length && out[out.length - 1] === "") out.pop();
    if (out.length) out.push("");
    out.push(header, ...bodyLines);
  }
  while (out.length && out[out.length - 1] === "") out.pop();
  return out.join("\n") + "\n";
}

doc = upsert(doc, `[marketplaces.${mpName}]`, [
  `source_type = "git"`,
  `source = "${repoUrl}"`,
  `ref = "${ref}"`,
]);
doc = upsert(doc, `[plugins."${pluginName}@${mpName}"]`, [`enabled = true`]);
fs.writeFileSync(cfgPath, doc, "utf8");
JS
  elif command -v python3 >/dev/null 2>&1; then
    python3 - "$CONFIG_TOML" "$MARKETPLACE_NAME" "$PLUGIN_NAME" "https://github.com/$REPO.git" "$REF" <<'PY'
import sys, pathlib, re
cfg_path, mp_name, plugin_name, repo_url, ref = sys.argv[1:6]
p = pathlib.Path(cfg_path)
doc = p.read_text(encoding="utf-8")

def upsert(text: str, header: str, body: str) -> str:
    pat = re.compile(rf"(?ms)^{re.escape(header)}\n.*?(?=^\[|\Z)")
    block = f"{header}\n{body.strip()}\n\n"
    if pat.search(text):
        return pat.sub(block, text, count=1)
    if text and not text.endswith("\n"):
        text += "\n"
    if text and not text.endswith("\n\n"):
        text += "\n"
    return text + block

doc = upsert(doc, f"[marketplaces.{mp_name}]", f'source_type = "git"\nsource = "{repo_url}"\nref = "{ref}"')
doc = upsert(doc, f'[plugins."{plugin_name}@{mp_name}"]', "enabled = true")
p.write_text(doc, encoding="utf-8")
PY
  else
    echo "Error: neither node nor python3 found to update $CONFIG_TOML safely." >&2
    exit 1
  fi
}

check_prereqs
if CODEX_BIN=$(find_codex_cli); then
  install_via_codex_cli "$CODEX_BIN"
else
  install_without_codex_cli
fi

echo ""
echo "Done! LarkContact ($PLUGIN_NAME@$MARKETPLACE_NAME) is installed."
echo "Next steps:"
echo "  1. Restart Codex / ChatGPT Desktop app"
echo "  2. Open Plugins -> LarkContact -> Auth & Settings -> Authorize"
echo "  3. Type '@LarkContact' in the composer to search Feishu contacts & groups"
