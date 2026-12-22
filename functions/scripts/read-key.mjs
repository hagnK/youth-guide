/** Reads a key without showing it on screen. */
export function readKey(prompt) {
  const { stdin, stdout } = process;
  stdout.write(prompt);
  if (stdin.isTTY) stdin.setRawMode(true);
  stdin.setEncoding("utf8");
  return new Promise((resolve) => {
    let key = "";
    const finish = () => {
      stdin.off("data", onData);
      stdin.off("end", finish);
      if (stdin.isTTY) stdin.setRawMode(false);
      stdin.pause();
      stdout.write("\n");
      resolve(key.trim());
    };
    const onData = (chunk) => {
      // Drop terminal sequences such as arrow keys and paste markers.
      for (const char of chunk.replace(/\x1b\[[0-9;]*[A-Za-z~]/g, "")) {
        if (char === "\r" || char === "\n") return finish();
        if (char === "\u0003") {
          if (stdin.isTTY) stdin.setRawMode(false);
          stdout.write("\n취소했어요.\n");
          process.exit(130);
        }
        if (char === "\b" || char === "\x7f") key = key.slice(0, -1);
        else if (char >= " ") key += char;
      }
    };
    stdin.on("data", onData);
    stdin.once("end", finish);
  });
}
