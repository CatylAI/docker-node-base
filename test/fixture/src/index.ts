import {
  createServer,
  type IncomingMessage,
  type ServerResponse,
} from "node:http";
import process from "node:process";

const PORT = Number(process.env["APP_PORT"] ?? 3000);

const server = createServer(
  (req: IncomingMessage, res: ServerResponse): void => {
    if (req.url === "/health" && req.method === "GET") {
      const body = JSON.stringify({
        status: "ok",
        uid: process.getuid?.() ?? "unknown",
        pid: process.pid,
        uptime: process.uptime(),
      });
      res.writeHead(200, { "Content-Type": "application/json" });
      res.end(body);
      return;
    }

    res.writeHead(404, { "Content-Type": "application/json" });
    res.end(JSON.stringify({ error: "not found" }));
  },
);

server.listen(PORT, () => {
  const uid = process.getuid?.() ?? "unknown";
  process.stdout.write(
    `test-node-base listening on :${String(PORT)} (uid=${String(uid)})\n`,
  );
});
