require('dotenv').config({ path: '.env/.env.prod' });
const express = require('express');
const fetch = require('node-fetch');
const path = require('path');
const app = express();

const SPEECH_KEY = process.env.AZ_SPEECH_KEY;
const SPEECH_REGION = process.env.AZ_SPEECH_REGION || 'eastus';

if (!SPEECH_KEY) {
  console.error('Missing AZ_SPEECH_KEY in .env/.env.prod');
  process.exit(1);
}

app.use(express.static(path.join(__dirname)));

app.get('/token', async (req, res) => {
  try {
    const r = await fetch(`https://${SPEECH_REGION}.api.cognitive.microsoft.com/sts/v1.0/issueToken`, {
      method: 'POST',
      headers: {
        'Ocp-Apim-Subscription-Key': SPEECH_KEY,
        'Content-Type': 'application/x-www-form-urlencoded',
        'Content-Length': '0'
      }
    });
    if(!r.ok){
      const t = await r.text();
      return res.status(500).json({ error: 'Token request failed', details: t });
    }
    const token = await r.text();
    res.json({ token, region: SPEECH_REGION });
  } catch (e){
    res.status(500).json({ error: e.message });
  }
});

const port = process.env.PORT || 3000;
app.listen(port, ()=> console.log(`Serving on http://localhost:${port}`));
