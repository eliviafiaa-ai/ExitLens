const solc = require('solc'); const fs = require('fs'); const path = require('path');
const dir = path.join(__dirname, '..', 'contracts');
const sources = {};
for (const f of fs.readdirSync(dir)) sources[f] = {content: fs.readFileSync(path.join(dir, f), 'utf8')};
const out = JSON.parse(solc.compile(JSON.stringify({
  language: 'Solidity', sources,
  settings: {optimizer: {enabled: true, runs: 200}, outputSelection: {'*': {'*': ['abi', 'evm.bytecode.object']}}}
})));
const errs = (out.errors || []).filter(e => e.severity === 'error');
if (errs.length) { console.error(errs.map(e => e.formattedMessage).join('\n')); process.exit(1); }
for (const [file, cs] of Object.entries(out.contracts))
  for (const [name, c] of Object.entries(cs))
    console.log(`${file}:${name} bytecode ${(c.evm.bytecode.object.length / 2)} bytes`);
console.log('COMPILE OK');
