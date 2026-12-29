#!/bin/sh
set -eu

CODEX_HOME="${CODEX_HOME:-$HOME/.codex}"
MARKETPLACE_NAME="lark-contact-hub"
PLUGIN_NAME="lark-contact-hub"
CONFIG_TOML="$CODEX_HOME/config.toml"

rm -rf \
  "$CODEX_HOME/local-marketplaces/$MARKETPLACE_NAME" \
  "$CODEX_HOME/plugins/cache/$MARKETPLACE_NAME"

if [ -f "$CONFIG_TOML" ]; then
  python3 - "$CONFIG_TOML" "$MARKETPLACE_NAME" "$PLUGIN_NAME" <<'PY'
import sys, pathlib, re

cfg_path = pathlib.Path(sys.argv[1])
mp_name = sys.argv[2]
plugin_name = sys.argv[3]

text = cfg_path.read_text(encoding="utf-8")
for header in (
    f"[marketplaces.{mp_name}]",
    f'[plugins."{plugin_name}@{mp_name}"]',
):
    pattern = re.compile(rf"(?ms)\n?^{re.escape(header)}\n.*?(?=^\[|\Z)")
    text = pattern.sub("", text)

cfg_path.write_text(text.strip() + "\n", encoding="utf-8")
PY
fi

echo "Uninstalled Codex plugin '$PLUGIN_NAME@$MARKETPLACE_NAME'."
