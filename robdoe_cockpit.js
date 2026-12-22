const fs = require('fs');
const path = require('path');
const crypto = require('crypto');

const LEDGER_DIR = path.join('C:', 'bitcoin-erc721', 'Matrix-Ledger');
if (!fs.existsSync(LEDGER_DIR)) fs.mkdirSync(LEDGER_DIR, { recursive: true });

const timestamp = new Date().toISOString();
const payload = `ROBDOENET_COCKPIT|HOST=RobdoeNet.com|TS=${timestamp}`;
const sha512 = crypto.createHash('sha512').update(payload).digest('hex');
const sha256 = crypto.createHash('sha256').update(sha512).digest('hex');

const seal = {
  host: 'RobdoeNet.com',
  timestamp,
  sha512,
  sha256,
  status: 'SEALED'
};

const outFile = path.join(LEDGER_DIR, `COCKPIT_SEAL_${Date.now()}.json`);
fs.writeFileSync(outFile, JSON.stringify(seal, null, 2), 'utf8');
console.log('=== ROBDOENET COCKPIT SEALED ===');
console.log(seal);