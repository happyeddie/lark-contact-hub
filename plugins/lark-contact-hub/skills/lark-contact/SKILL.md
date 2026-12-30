---
name: lark-contact
description: Search Feishu/Lark contacts and group chats (including Chinese pinyin and initials), read private/group conversations, and send Feishu messages strictly as the authorized personal user via the bundled single-binary Feishu MCP server (`lark-contact-hub`). Use whenever the user mentions a Feishu/Lark contact/group via `@LarkContact` (`feishu://conversation/...`), asks to check Feishu messages, or asks to send a Feishu message.
---

# Lark Contact Skill

Use the bundled `lark_contact` MCP server tools (`feishu_read_conversation`, `feishu_send_message`, `feishu_recall_message`, `feishu_find_contact`, `feishu_list_chat_members`, `feishu_open_settings`, `feishu_auth_status`, `feishu_authorize`, `feishu_probe`, `feishu_settings_read`, `feishu_settings_update`) for all Feishu/Lark operations.

## Identity & Mention URIs

- When the user selects a contact or group via Codex `@LarkContact`, the prompt includes a canonical URI like `feishu://conversation/<self_open_id>/<ou_xxx|oc_xxx>` (legacy `feishu:user/<open_id>` and `feishu:chat/<chat_id>` are also supported).
- **Never re-search** a contact when a canonical URI is already provided — pass the URI unchanged as `target` to `feishu_read_conversation` or `feishu_send_message`.
- If the user refers to a person or group only by plain text (Chinese name, pinyin, initials like `lxx`/`zs`, or `#group`), call `feishu_find_contact` first.
- If multiple candidates match, present their department / external tag and ask the user to pick one instead of guessing.

## Reading Conversations

- Always call `feishu_read_conversation` before answering or summarizing what was said in any Feishu chat. Never infer or fabricate chat history.

## Sending Messages (Personal Identity)

- Messages are sent **as the user themself** (`lark-cli im +messages-send --as user`, requiring the `im:message.send_as_user` scope).
- Keep content concise, natural, and free of unsolicited footers.
- Default format is **plain text** (`text`). Omit `format` and `card` for normal messages.
- **Agent-designed Feishu Cards**: When the user asks to send as a Feishu card (e.g. "用飞书卡片发送"), freely design a Feishu Card JSON 2.0 (`schema: "2.0"`) object tailored to the content and pass it via `feishu_send_message`'s `card` parameter:
  - Choose layout & style freely based on content — e.g. with or without `header` (`title`, optional `subtitle`, color `template` such as `blue`/`wathet`/`turquoise`/`green`/`yellow`/`orange`/`red`/`violet`/`purple`/`indigo`/`grey`, `text_tag_list`), `markdown`, `hr` dividers, `column_set` multi-column layouts, `table`, `collapsible_panel`, or URL link `button` (`behaviors: [{ type: "open_url", default_url: "..." }]`).
  - Do not require a header banner if a clean minimal card fits better; do not include bot-callback interactive actions (messages are sent as personal user, not a bot with a webhook).
  - For a quick minimalist Markdown card, passing `format: "card"` with `text` also works.
- Never claim delivery unless `feishu_send_message` succeeds and returns a `message_id`.

## Recalling Messages

- Only call `feishu_recall_message` when the user **explicitly** asks to recall/withdraw a message.
- Pass the exact `message_id` (`om_...`) returned by `feishu_send_message` or read from `feishu_read_conversation` (each message line includes `[om_...]`).
- If it is ambiguous which message to recall, list the candidate messages (time + snippet + `message_id`) and ask the user to confirm before calling `feishu_recall_message`.
- Recall executes as the authorized personal user (`lark-cli im messages delete --as user --yes`) and is subject to Feishu's recall time window and sender/group-admin permissions.

## Settings & Personal Authorization (`lark-cli`)

- When the user asks to open Feishu settings, check login status, or complete one-click QR authorization, call `feishu_open_settings` (renders the interactive settings & QR auth MCP App inline).
- If any tool reports missing login or missing scopes (such as `im:message.send_as_user`):
  1. Call `feishu_open_settings` (or `feishu_auth_status` + `feishu_authorize` passing the missing scopes).
  2. Share the verification URL and confirmation code clearly if not already shown inline.
  3. After the user approves, call `feishu_probe` to sync recent contacts and group chats.
