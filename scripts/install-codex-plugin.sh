#!/bin/sh
set -eu

ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
MARKETPLACE_NAME="lark-contact-hub"
PLUGIN_NAME="lark-contact-hub"
PLUGIN_SRC="$ROOT/plugins/$PLUGIN_NAME"
PLUGIN_VERSION=$(node -e 'console.log(JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).version)' "$PLUGIN_SRC/.codex-plugin/plugin.json")

MARKETPLACE_DIR="$CODEX_HOME/local-marketplaces/$MARKETPLACE_NAME"
MARKETPLACE_PLUGIN_DIR="$MARKETPLACE_DIR/plugins/$PLUGIN_NAME"
CACHE_DIR="$CODEX_HOME/plugins/cache/$MARKETPLACE_NAME/$PLUGIN_NAME/$PLUGIN_VERSION"
CONFIG_TOML="$CODEX_HOME/config.toml"

cd "$ROOT"
echo "1/3 Building release single-binary MCP server..."
cargo build --release

mkdir -p "$ROOT/bin"
cp "$ROOT/target/release/lark-contact-hub" "$ROOT/bin/lark-contact-hub"
chmod +x "$ROOT/bin/lark-contact-hub"

echo "2/3 Assembling clean Codex local marketplace at $MARKETPLACE_DIR..."
rm -rf "$MARKETPLACE_DIR" "$CACHE_DIR"
mkdir -p "$MARKETPLACE_DIR/.agents/plugins" "$MARKETPLACE_PLUGIN_DIR" "$CACHE_DIR"

cp "$ROOT/.agents/plugins/marketplace.json" "$MARKETPLACE_DIR/.agents/plugins/marketplace.json"
cp -R "$PLUGIN_SRC/." "$MARKETPLACE_PLUGIN_DIR/"
cp "$ROOT/bin/lark-contact-hub" "$MARKETPLACE_PLUGIN_DIR/bin/lark-contact-hub"
chmod +x "$MARKETPLACE_PLUGIN_DIR/bin/lark-contact-hub" "$MARKETPLACE_PLUGIN_DIR/bin/launcher.mjs"

cp -R "$MARKETPLACE_PLUGIN_DIR/." "$CACHE_DIR/"

echo "3/3 Registering local marketplace & enabling plugin in $CONFIG_TOML..."
mkdir -p "$CODEX_HOME"
touch "$CONFIG_TOML"

python3 - "$CONFIG_TOML" "$MARKETPLACE_NAME" "$PLUGIN_NAME" "$MARKETPLACE_DIR" <<'PY'
import sys, pathlib, re

cfg_path = pathlib.Path(sys.argv[1])
mp_name = sys.argv[2]
plugin_name = sys.argv[3]
mp_dir = sys.argv[4]

text = cfg_path.read_text(encoding="utf-8")

def upsert_section(doc: str, header: str, body: str) -> str:
    pattern = re.compile(rf"(?ms)^{re.escape(header)}\n.*?(?=^\[|\Z)")
    block = f"{header}\n{body.strip()}\n\n"
    if pattern.search(doc):
        return pattern.sub(block, doc, count=1)
    if doc and not doc.endswith("\n"):
        doc += "\n"
    if doc and not doc.endswith("\n\n"):
        doc += "\n"
    return doc + block

text = upsert_section(
    text,
    f"[marketplaces.{mp_name}]",
    f'source_type = "local"\nsource = "{mp_dir}"',
)
text = upsert_section(
    text,
    f'[plugins."{plugin_name}@{mp_name}"]',
    "enabled = true",
)

cfg_path.write_text(text, encoding="utf-8")
PY

echo ""
echo "Done! Installed Codex plugin '$PLUGIN_NAME@$MARKETPLACE_NAME' (v$PLUGIN_VERSION)."
echo "Restart Codex, then type '@LarkContact' in the Codex composer to search Feishu contacts & groups."
