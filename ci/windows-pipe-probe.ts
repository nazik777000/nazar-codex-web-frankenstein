import { createConnection, createServer, type Socket } from "node:net";

const sleep = (ms: number) => new Promise<void>(resolve => setTimeout(resolve, ms));
const pipeName = (name: string) => `\\\\.\\pipe\\nazar-franken-${process.pid}-${name}-${Math.random().toString(16).slice(2)}`;

type ProbeResult = {
  name: string;
  frame: boolean;
  clientEnd: boolean;
  clientClose: boolean;
  serverFinish: boolean;
  serverClose: boolean;
  elapsedMs: number;
  timeout: boolean;
};

async function probe(
  name: string,
  serverReply: (socket: Socket, frame: string) => void,
  clientFrame?: (socket: Socket) => void,
): Promise<ProbeResult> {
  const path = pipeName(name);
  let serverSocket: Socket | undefined;
  let serverFinish = false;
  let serverClose = false;
  const server = createServer(socket => {
    serverSocket = socket;
    socket.on("error", () => {});
    socket.on("finish", () => { serverFinish = true; });
    socket.on("close", () => { serverClose = true; });
    socket.setEncoding("utf8");
    socket.once("data", () => {
      serverReply(socket, JSON.stringify({ ok: true, name }) + "\n");
    });
  });
  await new Promise<void>((resolve, reject) => {
    server.once("error", reject);
    server.listen(path, resolve);
  });

  const started = performance.now();
  const client = createConnection(path);
  client.setEncoding("utf8");
  let buffered = "";
  let frame = false;
  let clientEnd = false;
  let clientClose = false;
  let frameActionDone = false;
  client.on("error", () => {});
  client.on("end", () => { clientEnd = true; });
  const closed = new Promise<void>(resolve => client.on("close", () => { clientClose = true; resolve(); }));
  client.on("data", chunk => {
    buffered += chunk;
    if (!frame && buffered.includes("\n")) {
      frame = true;
      if (!frameActionDone) {
        frameActionDone = true;
        clientFrame?.(client);
      }
    }
  });
  client.once("connect", () => client.write("request\n"));

  const outcome = await Promise.race([closed.then(() => "closed" as const), sleep(1500).then(() => "timeout" as const)]);
  const elapsedMs = Math.round(performance.now() - started);
  if (outcome === "timeout") {
    client.destroy();
    serverSocket?.destroy();
    await Promise.race([closed, sleep(100)]);
  }
  await new Promise<void>(resolve => server.close(() => resolve()));
  return { name, frame, clientEnd, clientClose, serverFinish, serverClose, elapsedMs, timeout: outcome === "timeout" };
}

const cases: Array<[string, (s: Socket, frame: string) => void, ((s: Socket) => void)?]> = [
  ["baseline-end", (s, frame) => s.end(frame)],
  ["end-callback-destroy", (s, frame) => s.end(frame, () => s.destroy())],
  ["end-destroy-10ms", (s, frame) => { s.end(frame); setTimeout(() => s.destroy(), 10); }],
  ["end-destroy-50ms", (s, frame) => { s.end(frame); setTimeout(() => s.destroy(), 50); }],
  ["end-destroy-250ms", (s, frame) => { s.end(frame); setTimeout(() => s.destroy(), 250); }],
  ["write-callback-end", (s, frame) => s.write(frame, () => s.end())],
  ["client-end-after-frame", (s, frame) => s.end(frame), s => s.end()],
  ["client-destroy-after-frame", (s, frame) => s.end(frame), s => s.destroy()],
];

const results: ProbeResult[] = [];
for (const [name, serverReply, clientFrame] of cases) {
  const result = await probe(name, serverReply, clientFrame);
  results.push(result);
  console.log(JSON.stringify(result));
}

const viable = results.filter(r => r.frame && r.clientClose && !r.timeout);
console.log(`viable=${viable.map(r => r.name).join(",") || "none"}`);
if (viable.length === 0) process.exit(1);
