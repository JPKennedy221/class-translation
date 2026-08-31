// server.js — SPA + SSE broadcaster + host meta + Azure token (ECS-friendly)
const fs = require("fs");
try {
  // Optional: load local envs when running outside ECS; ignored if missing
  if (fs.existsSync(".env/.env.prod")) {
    require("dotenv").config({ path: ".env/.env.prod" });
  } else if (fs.existsSync(".env")) {
    require("dotenv").config();
  }
} catch (_) {}

const express = require("express");
const fetch = require("node-fetch");
const path = require("path");

const app = express();
app.set("trust proxy", 1);
app.use(express.json());

// ---------- Config (runtime via ECS TaskDefinition env/secrets) ----------
const PORT = process.env.PORT || 3000;
const SPEECH_KEY = process.env.AZ_SPEECH_KEY || ""; // Inject as ECS secret
const SPEECH_REGION = process.env.AZ_SPEECH_REGION || "eastus"; // Inject as ECS env

// ---------- Static SPA ----------
const STATIC_DIR = process.env.STATIC_DIR || path.resolve(__dirname);
app.use(express.static(STATIC_DIR, { maxAge: "1y", etag: true }));

// ---------- Health ----------
app.get("/health", (_req, res) => {
  // Don’t force Azure to be present for health; container should still register
  res.json({ ok: true, region: SPEECH_REGION, hasKey: !!SPEECH_KEY });
});

// ---------- Azure Speech token (accept GET or POST; POST is recommended) ----------
app.all("/token", async (_req, res) => {
  if (!SPEECH_KEY) {
    return res.status(503).json({ error: "AZ_SPEECH_KEY not configured" });
  }
  try {
    // Standard STS token endpoint
    const url = `https://${SPEECH_REGION}.api.cognitive.microsoft.com/sts/v1.0/issueToken`;
    const r = await fetch(url, {
      method: "POST",
      headers: { "Ocp-Apim-Subscription-Key": SPEECH_KEY },
      body: "", // ensure Content-Length: 0 to avoid HTTP 411
    });
    if (!r.ok) {
      const body = await r.text().catch(() => "");
      return res
        .status(502)
        .json({ error: "Azure token request failed", status: r.status, body });
    }
    const token = await r.text();
    res.json({ token, region: SPEECH_REGION });
  } catch (err) {
    res.status(500).json({ error: "Token fetch error", detail: String(err) });
  }
});

// ---------- SSE: clients + broadcast + host meta ----------
/** @type {Array<import('http').ServerResponse>} */
const clients = [];
let hostInfo = null; // { host:Boolean, status, recogLang, recogLabel, targetLang, targetLabel, ts }

function sseSend(res, obj) {
  res.write(`data: ${JSON.stringify(obj)}\n\n`);
}

app.get("/events", (req, res) => {
  res.set({
    "Content-Type": "text/event-stream",
    "Cache-Control": "no-cache",
    Connection: "keep-alive",
  });
  res.flushHeaders();

  // Send current host meta first
  if (hostInfo) sseSend(res, { kind: "host", ...hostInfo });

  clients.push(res);

  // Keepalive to stop proxies from closing idle streams
  const ping = setInterval(
    () => sseSend(res, { kind: "ping", ts: Date.now() }),
    25_000
  );

  req.on("close", () => {
    clearInterval(ping);
    const idx = clients.indexOf(res);
    if (idx >= 0) clients.splice(idx, 1);
  });
});

// Broadcast recognized/translated text to all followers
// Accept both shapes:
//   New (client): { kind: "partial"|"final", merged: string, ts?, recogLang?, targetLang?, ... }
//   Legacy      : { text: string, final?: boolean, recogLang?, targetLang?, ... }
app.post("/broadcast", (req, res) => {
  const incomingKind = req.body.kind; // "partial" | "final"
  const merged = req.body.merged ?? req.body.text ?? "";
  const isFinal =
    typeof req.body.final === "boolean"
      ? !!req.body.final
      : incomingKind === "final";

  const payload = {
    kind: incomingKind || (isFinal ? "final" : "partial"),
    merged, // preferred key used by current client
    text: merged, // legacy compatibility
    final: isFinal,
    recogLang: req.body.recogLang || req.body.recogLabel || "en-US",
    targetLang: req.body.targetLang || req.body.targetLabel || "es-MX",
    ts: Date.now(),
  };

  for (const c of clients) sseSend(c, payload);
  res.sendStatus(204);
});

// Host sets session-wide language + status; followers receive via SSE
// body: { status?, recogLang?, recogLabel?, targetLang?, targetLabel? }
app.post("/host", (req, res) => {
  hostInfo = {
    host: true,
    status: req.body.status || "",
    recogLang: req.body.recogLang || "en-US",
    recogLabel: req.body.recogLabel,
    targetLang: req.body.targetLang || "es-MX",
    targetLabel: req.body.targetLabel,
    ts: Date.now(),
  };
  const payload = { kind: "host", ...hostInfo };
  for (const c of clients) sseSend(c, payload);
  res.sendStatus(204);
});

// ---------- SPA fallback ----------
app.get("*", (req, res, next) => {
  // Don’t hijack API routes
  if (
    req.path.startsWith("/api") ||
    req.path.startsWith("/events") ||
    req.path.startsWith("/broadcast") ||
    req.path.startsWith("/host") ||
    req.path.startsWith("/token") ||
    req.path.startsWith("/health")
  ) {
    return next();
  }
  res.sendFile(path.join(STATIC_DIR, "index.html"));
});

// ---------- Start & graceful shutdown (important for ECS rolling updates) ----------
const server = app.listen(PORT, () => {
  console.log(`Server listening on :${PORT}`);
});

function shutdown(sig) {
  console.log(`${sig} received, draining ${clients.length} SSE clients...`);
  for (const c of clients) {
    try {
      c.end();
    } catch {}
  }
  server.close((err) => {
    if (err) {
      console.error("Error during shutdown:", err);
      process.exit(1);
    }
    process.exit(0);
  });
}
process.on("SIGTERM", () => shutdown("SIGTERM"));
process.on("SIGINT", () => shutdown("SIGINT"));
