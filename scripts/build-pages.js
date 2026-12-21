// Build static GitHub Pages bundle into dist-pages/ (index + riskEngine.js).
const fs=require('fs'),path=require('path');
const root=path.join(__dirname,'..'),out=path.join(root,'dist-pages');
fs.mkdirSync(out,{recursive:true});
let html=fs.readFileSync(path.join(root,'frontend','index.html'),'utf8');
html=html.replace('../src/riskEngine.js','./riskEngine.js');
fs.writeFileSync(path.join(out,'index.html'),html);
fs.copyFileSync(path.join(root,'src','riskEngine.js'),path.join(out,'riskEngine.js'));
console.log('dist-pages:',fs.readdirSync(out).join(', '));
