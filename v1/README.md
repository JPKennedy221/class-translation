# Azure Speech Real-time EN→ES Translator — Sentence Aggregator

This build aggregates recognized chunks into full sentences before committing them to the transcript to avoid **truncation** and **split lines**.

## Key behavior
- **Interim (streaming)** still shows live updates (dimmed) for perceived speed.
- **Final (recognized)** chunks are **buffered and concatenated** until a sentence-ending mark is seen (`. ! ? … ¡ ¿`). Then the whole sentence is committed as a single line.
- On **Stop**, any leftover buffer is flushed as a final line so nothing is lost.

Other improvements retained:
- Token **auto-refresh** (~9 min) with hot-swap.
- **Stable partials**, tuned **endpointing** (end silence 1600 ms, initial 5000 ms).
- High-quality mic capture with `echoCancellation` + `noiseSuppression`.

## Setup
```bash
cp .env/.env.prod.example .env/.env.prod
# edit AZ_SPEECH_KEY and AZ_SPEECH_REGION=eastus
npm install
npm start
# open http://localhost:3000
```

## Tuning
- Want shorter/longer sentences? Adjust the `SENTENCE_END` regex in `index.html`.
- Want faster partial updates? Reduce `throttleMs` (250 → 150 ms).

