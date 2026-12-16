// node loaders.mjs <work> <pageId> [name,name,...] [--summary]
// Carriers stay on the page until the end (a later run may need them again); removeCarriers cleans up.
// One use_figma body that runs those data carriers in order, each with the script from the `lib` carrier.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
const [work, pageId, names] = process.argv.slice(2);
const plan = JSON.parse(readFileSync(join(work, 'plan.json'), 'utf8'));
const lib = plan.files.find((f) => f.name === 'lib');
const want = (names || plan.files.filter((f) => f.name !== 'lib').map((f) => f.name).join(',')).split(',');
const hashes = want.map((n) => plan.files.find((f) => f.name === n).hash);
// decode(h): the JSON a carrier holds in its private chunk (by hand: Figma has no TextDecoder)
const dec = `const D=async h=>{const b=await figma.getImageByHash(h).getBytesAsync();let p=8,s=null;while(p<b.length){const n=(b[p]<<24|b[p+1]<<16|b[p+2]<<8|b[p+3])>>>0;if(b[p+4]==112&&b[p+5]==116&&b[p+6]==82&&b[p+7]==106){s=b.subarray(p+8,p+8+n);break}p+=12+n}let o='',i=0;while(i<s.length){let c=s[i++];if(c>127){if(c<224)c=(c&31)<<6|s[i++]&63;else if(c<240)c=(c&15)<<12|(s[i++]&63)<<6|s[i++]&63;else c=(c&7)<<18|(s[i++]&63)<<12|(s[i++]&63)<<6|s[i++]&63}o+=String.fromCodePoint(c)}return JSON.parse(o)};`;
const sum = 'x=>x.stats?{id:x.id,v:x.variantIds.length,o:x.stats.overrides,m:[x.stats.missingSlots,x.stats.nestedMismatch,x.stats.missingIcons,x.stats.fontFailed].filter(a=>a.length),mi:x.stats.missingImages,me:x.stats.measure&&{c:x.stats.measure.checked,off:x.stats.measure.off,ex:x.stats.measure.explained,f:x.stats.measure.first.slice(0,2)},un:x.stats.unlinked,rm:x.stats.removed,rf:[...new Set(x.stats.refused.map(r=>r.replace(new RegExp(" [(][^)]*[)]"),"").split(":")[0]))]}:x';
console.log(`${dec}const L=(await D(${JSON.stringify(lib.hash)})).lib,cp=await figma.getNodeByIdAsync(${JSON.stringify(pageId)}),out=[];for(const h of ${JSON.stringify(hashes)}){const d=await D(h);try{out.push((await new Function('figma','data',L)(figma,{kind:d.kind,data:d.data})).map(${sum}))}finally{try{await figma.setCurrentPageAsync(cp)}catch(e){}}}return out`);
