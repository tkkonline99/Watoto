#!/usr/bin/env node
/**
 * Scans `<inputDir>/<lang>/*.mp3` and `<inputDir>/<lang>.zip` (for en, sw, fr)
 * and writes `voice_pack_index.json` matching `VoicePackService` in the mobile app.
 *
 * Usage: node tools/generate_voice_pack_manifest.mjs <voice_packs_dir>
 */
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

const SAFE_MP3_NAME = /^[A-Za-z0-9._-]+\.mp3$/;

function readRegularFileNoSymlink(filePath) {
  const st = fs.lstatSync(filePath);
  if (st.isSymbolicLink() || !st.isFile()) {
    throw new Error(`Refusing to read non-regular or symlinked file: ${filePath}`);
  }
  return fs.readFileSync(filePath);
}

const rootDir = path.resolve(process.argv[2] ?? 'dist/voice_packs');
const langs = ['en', 'sw', 'fr'];
const index = {
  version: 2,
  generatedAt: new Date().toISOString(),
  zips: {},
  packs: {},
};

for (const lang of langs) {
  const zipPath = path.join(rootDir, `${lang}.zip`);
  if (fs.existsSync(zipPath)) {
    const zipBuf = readRegularFileNoSymlink(zipPath);
    const sha256 = crypto.createHash('sha256').update(zipBuf).digest('hex');
    index.zips[lang] = { bytes: zipBuf.length, sha256 };
  }

  const dir = path.join(rootDir, lang);
  if (!fs.existsSync(dir)) {
    index.packs[lang] = { clipCount: 0, totalBytes: 0, files: [] };
    continue;
  }
  const dirStat = fs.lstatSync(dir);
  if (dirStat.isSymbolicLink() || !dirStat.isDirectory()) {
    throw new Error(`Refusing symlinked or non-directory pack path: ${dir}`);
  }
  const files = fs
    .readdirSync(dir)
    .filter((f) => f.endsWith('.mp3'))
    .sort();
  let totalBytes = 0;
  const entries = files.map((file) => {
    if (!SAFE_MP3_NAME.test(file) || file.includes('..')) {
      throw new Error(`Unsafe MP3 filename rejected: ${file}`);
    }
    const buf = readRegularFileNoSymlink(path.join(dir, file));
    totalBytes += buf.length;
    const sha256 = crypto.createHash('sha256').update(buf).digest('hex');
    return { file, bytes: buf.length, sha256 };
  });
  index.packs[lang] = { clipCount: entries.length, totalBytes, files: entries };
}

fs.mkdirSync(rootDir, { recursive: true });
const outPath = path.join(rootDir, 'voice_pack_index.json');
fs.writeFileSync(outPath, JSON.stringify(index, null, 2) + '\n', 'utf8');
console.log(`Wrote ${outPath}`);
