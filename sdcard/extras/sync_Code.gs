// Sticky sync v2. Deploy as a web app: Execute as "Me", access "Anyone".
const KEY = 'CHANGE_ME';          // must match key= in /sync.cfg on the Sticky
const ROOT = 'writing';           // Sticky -> Drive (in My Drive)
const DOWN = 'to-sticky';         // Drive -> Sticky (in My Drive)
const MAX_BYTES = 65536;          // most the Sticky can take in one file

function reply(text) {
  return ContentService.createTextOutput(text).setMimeType(ContentService.MimeType.TEXT);
}

function child(parent, name) {
  const it = parent.getFoldersByName(name);
  return it.hasNext() ? it.next() : parent.createFolder(name);
}

function doPost(e) {
  try {
    const q = (e && e.parameter) || {};
    if (KEY === 'CHANGE_ME' || q.k !== KEY) return reply('ERR bad key');
    if (q.a === 'list') return listDown();
    if (q.a === 'get') return getDown(String(q.id || ''));
    return upload(e, q);
  } catch (err) {
    return reply('ERR ' + err.message);
  }
}

function upload(e, q) {
  const parts = String(q.p || '').split('/').filter(s => s && s !== '.' && s !== '..');
  const name = parts.pop();
  if (!name || !/\.(md|txt|markdown)$/i.test(name)) return reply('ERR bad file name');
  const body = e.postData ? e.postData.contents : '';
  if (!body) return reply('ERR empty file');

  let folder = child(DriveApp.getRootFolder(), ROOT);
  parts.forEach(p => { folder = child(folder, p); });

  const found = folder.getFilesByName(name);
  if (!found.hasNext()) {
    folder.createFile(name, body, 'text/plain');
    return reply('OK new');
  }
  const file = found.next();
  const old = file.getBlob().getDataAsString('UTF-8');
  if (old === body) return reply('OK same');

  // keep the previous version next to it, as name.prev.md
  const prev = name.replace(/(\.[^.]+)$/, '.prev$1');
  const p = folder.getFilesByName(prev);
  if (p.hasNext()) p.next().setContent(old);
  else folder.createFile(prev, old, 'text/plain');
  file.setContent(body);
  return reply('OK updated');
}

// characters the SD card cannot hold in a file name
function cleanName(s) {
  return String(s).replace(/[\\\/:*?"<>|\x00-\x1f]/g, '-').replace(/^[.\s]+/, '').trim();
}

// everything in to-sticky the Sticky can take, keyed by the path it will have there
function downFiles() {
  const out = {};
  function walk(folder, prefix, depth) {
    const files = folder.getFiles();
    while (files.hasNext()) {
      const f = files.next();
      const isDoc = f.getMimeType() === 'application/vnd.google-apps.document';
      let name = cleanName(f.getName());
      if (!/\.(md|txt|markdown)$/i.test(name)) {
        if (!isDoc) continue;
        name += '.txt';
      }
      if (/\.(prev|drive\d*)\.\w+$/i.test(name)) continue;
      const path = prefix + name;
      const ver = f.getLastUpdated().getTime();
      if (!out[path] || ver > out[path].ver) out[path] = { file: f, isDoc: isDoc, ver: ver };
    }
    if (depth >= 3) return;
    const subs = folder.getFolders();
    while (subs.hasNext()) {
      const s = subs.next();
      const n = cleanName(s.getName());
      if (n) walk(s, prefix + n + '/', depth + 1);
    }
  }
  walk(child(DriveApp.getRootFolder(), DOWN), '', 0);
  return out;
}

function listDown() {
  const files = downFiles();
  const lines = Object.keys(files).sort().map(
    path => files[path].file.getId() + '\t' + files[path].ver + '\t' + path);
  return reply(['OK list'].concat(lines).join('\n'));
}

function getDown(id) {
  // only hand out files that are inside to-sticky
  const hit = Object.values(downFiles()).filter(x => x.file.getId() === id)[0];
  if (!hit) return reply('ERR not in ' + DOWN);
  let text = hit.isDoc
    ? DocumentApp.openById(id).getBody().getText()
    : hit.file.getBlob().getDataAsString('UTF-8');
  text = text.replace(/^﻿/, '').replace(/\r\n?/g, '\n');
  if (Utilities.newBlob(text).getBytes().length > MAX_BYTES) return reply('ERR over 64K');
  return reply('OK get\n' + text);
}

// Run this once from the editor to grant access. Safe to run again.
function authorise() {
  child(DriveApp.getRootFolder(), ROOT);
  child(DriveApp.getRootFolder(), DOWN);
  // makes Google ask for Docs access too
  if (false) DocumentApp.openById('');
  Logger.log('Authorised. Folders "' + ROOT + '" and "' + DOWN + '" are in My Drive.');
}
