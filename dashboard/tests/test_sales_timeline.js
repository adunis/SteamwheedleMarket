const assert = require('node:assert/strict');
const { model, render, localParts } = require('../sales-timeline.js');
const stamp = text => Date.parse(text) / 1000;
let start = stamp('2026-12-06T22:30:00Z');
let m = model({intervals:[[start,start+3600,8]]},start+3600);
assert.equal(m.cells[6*24+23].units,4); // Sunday 23:30 Rome
assert.equal(m.cells[0].units,4);       // Monday 00:00 Rome
assert.equal(m.cells[0].hours,.5);
assert.equal(m.cells[1].rate,null);    // Unobserved, not zero
assert.equal(m.cells.reduce((s,c)=>s+c.units,0),8);
assert.equal(localParts(stamp('2026-12-07T00:00:00Z')).hour,1);
start=stamp('2026-03-29T00:00:00Z');
m=model({intervals:[[start,start+10800,12]]},start+10800);
assert.equal(m.cells[6*24+2].rate,null); // Rome spring-forward skips 02:00
assert.equal(m.cells[6*24+3].units,4);
assert.equal(m.cells.reduce((s,c)=>s+c.hours,0),3);
start=stamp('2026-10-25T00:00:00Z');
m=model({intervals:[[start,start+7200,10]]},start+7200);
assert.equal(m.cells[6*24+2].hours,2); // Both fall-back hours are real exposure
assert.equal(m.cells[6*24+2].rate,5);
assert.equal(m.cells[6*24+2].dates,1);
m=model({intervals:[[start,start+3600,0]]},start+3600);
assert.equal(m.cells[6*24+2].rate,0);
assert.equal(m.windows.length,0);
const legacy=Array.from({length:24},()=>({hours:1,units:10}));
m=model({legacyHourly:legacy},stamp('2026-12-07T12:00:00Z'));
assert.equal(m.covered,0); // Never invent a weekday from the old daily profile
assert.equal(m.legacy[1].rate,10);
assert.equal((render(m).match(/data-week-cell=/g)||[]).length,168);
start=stamp('2026-12-07T18:00:00Z');
m=model({intervals:[[start,start+10800,30]]},start+10800);
assert.equal(m.windows[0].repeated,false);
m=model({intervals:[[start,start+10800,30],[start+7*86400,start+7*86400+10800,30]]},start+8*86400);
assert.equal(m.windows[0].repeated,true);
assert.equal(m.windows[0].day,0);
assert.equal(m.windows[0].hour,19);
console.log('Weekly timeline tests passed: Rome, midnight, DST, exposure, missing vs zero, legacy separation, repeat coverage and all 168 cells.');
