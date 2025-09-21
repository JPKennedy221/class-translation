// server.js — merged-line SSE broadcaster + host meta
require("dotenv").config({ path: ".env/.env.prod" });
const express = require("express");
const fetch = require("node-fetch");
const path = require("path");

const app = express();
app.use(express.json());

const SPEECH_KEY = process.env.AZ_SPEECH_KEY;
const SPEECH_REGION = process.env.AZ_SPEECH_REGION || "eastus";
if (!SPEECH_KEY) {
  console.error("Missing AZ_SPEECH_KEY in .env/.env.prod");
  process.exit(1);
}

// Serve static files (index.html, classless.css, etc.)
app.use(express.static(path.join(__dirname)));

// Azure Speech token (host uses this)
app.get("/token", async (_req, res) => {
  try {
    const r = await fetch(
      `https://${SPEECH_REGION}.api.cognitive.microsoft.com/sts/v1.0/issueToken`,
      {
        method: "POST",
        headers: {
          "Ocp-Apim-Subscription-Key": SPEECH_KEY,
          "Content-Type": "application/x-www-form-urlencoded",
          "Content-Length": "0",
        },
      }
    );
    if (!r.ok) {
      const t = await r.text();
      return res
        .status(500)
        .json({ error: "Token request failed", details: t });
    }
    const token = await r.text();
    res.json({ token, region: SPEECH_REGION });
  } catch (e) {
    res.status(500).json({ error: e.message });
  }
});

// ---- SSE fanout (merged lines only) ----
const clients = new Set(); // active SSE connections
const history = []; // last N *final* merged lines for late-joiners
const HISTORY_MAX = 100;
let hostInfo = null; // { status, recogLang, recogLabel, targetLang, targetLabel, ts }

function sseSend(res, data) {
  res.write(`data: ${JSON.stringify(data)}\n\n`);
}

app.get("/events", (req, res) => {
  res.set({
    "Content-Type": "text/event-stream",
    "Cache-Control": "no-cache",
    Connection: "keep-alive",
  });
  res.flushHeaders();

  // 1) Send latest host meta first (if known)
  if (hostInfo) sseSend(res, { kind: "host", ...hostInfo });

  // 2) Then send recent finals so late-joiners have context
  for (const item of history) sseSend(res, item);

  clients.add(res);

  // Heartbeat
  const hb = setInterval(() => res.write(":\n\n"), 15000);
  req.on("close", () => {
    clearInterval(hb);
    clients.delete(res);
  });
});

// Host posts merged transcript lines here
// Body: { kind: 'partial'|'final', merged: string, ts?: number }
app.post("/broadcast", (req, res) => {
  const kind = req.body.kind === "final" ? "final" : "partial";
  const ts = typeof req.body.ts === "number" ? req.body.ts : Date.now();
  const merged = (req.body.merged ?? "").toString();
  if (!merged.trim()) return res.sendStatus(204);

  const payload = { kind, merged, ts };

  if (kind === "final") {
    history.push(payload);
    if (history.length > HISTORY_MAX) history.shift();
  }
  for (const c of clients) sseSend(c, payload);
  res.sendStatus(204);
});

// Host posts status / language settings here
// Body: { status: 'idle'|'authorizing'|'listening'|'session started'|..., recogLang, recogLabel, targetLang, targetLabel, ts? }
app.post("/host", (req, res) => {
  const ts = typeof req.body.ts === "number" ? req.body.ts : Date.now();
  hostInfo = {
    status: req.body.status || "idle",
    recogLang: req.body.recogLang || "en-US",
    recogLabel: req.body.recogLabel || req.body.recogLang || "en-US",
    targetLang: req.body.targetLang || "es-MX",
    targetLabel: req.body.targetLabel || req.body.targetLang || "es-MX",
    ts,
  };
  const payload = { kind: "host", ...hostInfo };
  for (const c of clients) sseSend(c, payload);
  res.sendStatus(204);
});

const port = process.env.PORT || 3000;
app.listen(port, () => {
  console.log(`Serving on http://localhost:${port}`);
});
