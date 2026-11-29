// Builds test/fixtures/sheetconv_1money.json — SheetConv's output for a
// 1Money export (GitHub #215) — through the same steps the page takes:
// the file's raw UTF-8 bytes → SheetConv.decodeText → SheetJS → analyze →
// build. test/sheetconv_import_test.dart then imports it with the app's own
// importer.
//
//   node tool/sheetconv_1money_fixture.js
//
// Exits non-zero, writing nothing, if the conversion loses Arabic text or
// emoji, or reads a 1Money column the wrong way round.
'use strict';

const assert = require('assert');
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const SC = require(path.join(root, 'website/js/sheetconv-core.js'));
const XLSX = require(path.join(root, 'website/js/xlsx.full.min.js'));

// 1Money's export columns. Both ways an income row can read — category
// first ("Salary → Bank") or account first ("Bank → Gifts") — are here.
const csv = [
  'DATE,TYPE,FROM ACCOUNT,TO ACCOUNT / TO CATEGORY,AMOUNT,CURRENCY,AMOUNT 2,CURRENCY 2,TAGS,NOTES',
  '03/11/2026,Expense,Cash,🍔 Food,12.5,JOD,12.5,JOD,,غداء مع العائلة',
  '05/11/2026,Expense,Bank,🚕 Transport,4,JOD,4,JOD,work,Taxi ✨',
  '01/11/2026,Income,Salary,Bank,900,JOD,900,JOD,,راتب نوفمبر',
  '10/11/2026,Income,Bank,Gifts,50,JOD,50,JOD,,',
  '12/11/2026,Transfer,Bank,Cash,100,JOD,100,JOD,,ATM',
].join('\r\n');

// ── Decoding ────────────────────────────────────────────────────────────────
const bytes = new Uint8Array(Buffer.from(csv, 'utf8'));
assert.strictEqual(SC.decodeText(bytes), csv, 'UTF-8 without a BOM');
const bom = new Uint8Array([0xEF, 0xBB, 0xBF, ...bytes]);
assert.strictEqual(SC.decodeText(bom), csv, 'UTF-8 with a BOM');
const utf16 = new Uint8Array([0xFF, 0xFE, ...Buffer.from(csv, 'utf16le')]);
assert.strictEqual(SC.decodeText(utf16), csv, 'UTF-16 LE with a BOM');
// "Café" as an old Windows export writes it: é = 0xE9, not valid UTF-8.
assert.strictEqual(SC.decodeText(new Uint8Array([0x43, 0x61, 0x66, 0xE9])), 'Café', 'Windows-1252');
assert.strictEqual(SC.decodeText(new Uint8Array([0x50, 0x4B, 3, 4])), null, 'xlsx stays bytes');
// An emoji is never cut in half at a name's length limit.
assert.strictEqual(SC.clip('ab🍔', 3), 'ab');

// ── The page's steps ────────────────────────────────────────────────────────
const wb = XLSX.read(SC.decodeText(bytes), { type: 'string', cellDates: false, cellStyles: true });
const aoa = XLSX.utils.sheet_to_json(wb.Sheets[wb.SheetNames[0]], { header: 1, raw: true, defval: '', blankrows: true });
const headerRow = SC.detectHeaderRow(aoa);
const headers = aoa[headerRow].map(SC.headerText);
const rows = aoa.slice(headerRow + 1);
const a = SC.analyze(headers, rows, []);

assert.strictEqual(a.layout, 'typed');
assert.strictEqual(headers[a.mapping.flowTo], 'TO ACCOUNT / TO CATEGORY');
assert.strictEqual(headers[a.mapping.account], 'FROM ACCOUNT');
assert.strictEqual(a.mapping.category, -1);
assert.deepStrictEqual(
  SC.collectAccounts(rows, a.mapping, 'medium', 'Cash', {}),
  ['Cash', 'Bank'],
  'Salary and Gifts are categories, not accounts',
);

const result = SC.build({
  headers, rows, firstRowNumber: headerRow + 2,
  mode: 'medium', mapping: a.mapping, typeMap: {}, dateOrder: a.dateOrder,
  currency: 'JOD', defaultAccountName: 'Cash', accountSettings: {},
  subcategories: false, columnRoles: {},
  now: new Date(2026, 10, 29, 10, 0, 0),
});
assert.deepStrictEqual(result.summary.skipped, []);
assert.deepStrictEqual(result.summary.counts, { income: 2, expense: 2, transfer: 1, personOut: 0, personIn: 0 });
const notes = result.backup.transactions.map((t) => t.note);
assert.ok(notes.includes('غداء مع العائلة'), 'Arabic note survives');
assert.ok(notes.includes('Taxi ✨'), 'emoji note survives');
const catNames = result.backup.categories.map((c) => c.name);
assert.ok(catNames.includes('🍔 Food') && catNames.includes('Gifts'), 'emoji and income categories');

const out = path.join(root, 'test/fixtures/sheetconv_1money.json');
fs.writeFileSync(out, JSON.stringify(result.backup, null, 2) + '\n');
console.log('wrote', path.relative(root, out), '—', result.summary.transactions, 'transactions');
