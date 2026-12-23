// POC (not for production yet): after a save, post the summary into the LINE chat the form was opened from, as the
// rep's own message (liff.sendMessages). The rep is the sender, so LINE does not count it as an OA message.
// LINE only allows this in the LIFF browser opened from a 1:1, group or multi-person chat, and only once the rep has
// granted the chat_message.write scope. The saved screen shows what happened, so testers can see why a post failed.
import liff from "@line/liff";

const SCOPE = "chat_message.write";
const MAX_TEXT = 5000; // LINE text message limit
const WHERE = { utou: "1:1 chat", group: "group chat", room: "multi-person chat" };

function messageText(title, rows) {
  const lines = ["📝 " + title];
  rows.forEach((row) => {
    if (row.value) lines.push(row.label + ": " + row.value);
  });
  const text = lines.join("\n");
  return text.length > MAX_TEXT ? text.slice(0, MAX_TEXT - 1) + "…" : text;
}

/** Posts the summary; resolves to a line of text describing the result. Never throws: the save already succeeded. */
async function post(title, rows) {
  if (!liff.isInClient()) return "Not posted: opened outside LINE.";
  const context = liff.getContext();
  const type = context && context.type;
  if (!WHERE[type]) return "Not posted: not opened from a chat (" + (type || "unknown") + ").";
  try {
    const permission = await liff.permission.query(SCOPE);
    if (permission.state === "prompt") await liff.permission.requestAll();
    else if (permission.state === "unavailable")
      return "Not posted: this LIFF app has no " + SCOPE + " scope.";
    await liff.sendMessages([{ type: "text", text: messageText(title, rows) }]);
    return "Posted to this " + WHERE[type] + ".";
  } catch (error) {
    const detail = error ? ((error.code || "") + " " + (error.message || "")).trim() : "";
    return "Not posted (" + WHERE[type] + "): " + (detail || "unknown error");
  }
}

/** A status line for the saved screen; it starts as "Posting…" and updates when LINE answers. */
export function postSummaryToChat(title, rows) {
  const status = document.createElement("p");
  status.className = "sr-hint";
  status.textContent = "Posting to chat…";
  post(title, rows).then((text) => {
    status.textContent = text;
  });
  return status;
}
