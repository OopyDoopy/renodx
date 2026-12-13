// Node 22+: node generate-tonemap.mjs <path to renodx-dev/dump>
// Only create missing hash entry points. Never overwrite a hand-edited shader.
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { crc32 } from 'node:zlib';

const dump = process.argv[2];
const variants = new Map();
for (const file of readdirSync(dump)) {
  if (!/^0x[0-9A-F]{8}\.ps_5_0\.hlsl$/i.test(file)) continue;
  const source = readFileSync(join(dump, file), 'utf8');
  const body = source.split('void main')[1];
  if (!body?.includes('s_HDR.Sample(') || !body.includes('u_tonemap_param[1]')) continue;
  const binary = readFileSync(join(dump, file.replace(/hlsl$/, 'cso')));
  if (crc32(binary) !== Number(file.slice(0, 10))) throw Error(`CRC mismatch: ${file}`);

  const has = token => Number(body.includes(token));
  const dynamic = has('u_tonemap_param[2].y');
  const filmic = has('0.0333333');
  const uchimura = has('1.442695');
  const luts = has('s_ColorGradingLUT_0.') + has('s_ColorGradingLUT_1.');
  const contrast = has('u_contrast_factor');
  const hls = has('u_hls_offset');
  const chromatic = has('u_chromatic_param');
  const vignette = has('u_vf_param');
  const blur = has('s_Blur.');
  const godray = has('s_SSGodray.');
  if (filmic + uchimura !== 1 + dynamic || (dynamic ? godray : chromatic || vignette || blur)) {
    throw Error(`Unknown feature combination: ${file}`);
  }
  const variant = has('s_Bloom.') + (dynamic
    ? 2 * chromatic + 4 * vignette + 8 * hls + 16 * blur + 32 * luts + 96 * contrast
    : 192 + 2 * hls + 4 * godray + 8 * luts + 24 * contrast + 48 * filmic);
  if (variants.has(variant)) throw Error(`Ambiguous variant ${variant}: ${file}, ${variants.get(variant)}`);
  variants.set(variant, file);
}
if (variants.size !== 288) throw Error(`Expected 288 unique variants, found ${variants.size}`);
const output = new URL('./tonemap/', import.meta.url);
mkdirSync(output, { recursive: true });
for (const [variant, file] of variants) {
  const path = new URL(file, output);
  const entry = `#define TM_VARIANT ${variant}\n#include "../tonemap.hlsli"\n`;
  if (!existsSync(path)) writeFileSync(path, entry, { flag: 'wx' });
  else if (readFileSync(path, 'utf8').replaceAll('\r\n', '\n') !== entry) throw Error(`Check existing ${file}`);
}
console.log(`Verified ${variants.size} tonemap entry points`);