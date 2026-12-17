/* Dated auction comparisons -> a complete Monday–Sunday grid in Europe/Rome.
   Sales are inferred within snapshot intervals, never exact purchase timestamps. */
(function (root) {
  'use strict';
  const DAYS = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  const ZONE = 'Europe/Rome';
  const fmt = new Intl.DateTimeFormat('en-GB', {
    timeZone: ZONE, weekday: 'long', year: 'numeric', month: '2-digit', day: '2-digit',
    hour: '2-digit', hourCycle: 'h23'
  });
  const n = v => Number(v).toLocaleString(undefined, { maximumFractionDigits: 2 });
  const esc = v => String(v ?? '').replace(/[&<>"']/g, c => ({'&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'}[c]));
  const hh = h => String(h % 24).padStart(2, '0') + ':00';
  function localParts(stamp) {
    const p = Object.fromEntries(fmt.formatToParts(new Date(stamp * 1000)).map(x => [x.type, x.value]));
    return { day: DAYS.indexOf(p.weekday), hour: Number(p.hour), date: `${p.year}-${p.month}-${p.day}` };
  }
  function blank() { return { hours: 0, units: 0, dates: new Set() }; }
  function finish(c) { return { hours: c.hours, units: c.units, dates: c.dates.size, rate: c.hours > 0 ? c.units / c.hours : null }; }
  function model(data, now = Date.now() / 1000) {
    const raw = Array.from({length: 168}, blank);
    let latest = 0, first = null;
    for (const [start, end, units] of data.intervals || []) {
      if (!(end > start && end - start <= 10800 && units >= 0)) continue;
      latest = Math.max(latest, end); first = first == null ? start : Math.min(first, start);
      // Real UTC interval boundaries preserve the local date across midnight and DST.
      // A sub-hour split is allocation only, not finer observed purchase precision.
      for (let t = start; t < end;) {
        const next = Math.min(end, (Math.floor(t / 900) + 1) * 900);
        const p = localParts((t + next) / 2), cell = raw[p.day * 24 + p.hour];
        cell.hours += (next - t) / 3600;
        cell.units += units * (next - t) / (end - start);
        cell.dates.add(p.date); t = next;
      }
    }
    const cells = raw.map(finish);
    const covered = cells.filter(c => c.hours >= .5).length;
    // Best three-hour window must have coverage across all three cells, with >=1h each.
    // Two distinct local dates per cell are required before calling it a repeatable pattern.
    const windows = [];
    for (let i = 0; i < 168; i++) {
      const slice = [cells[i], cells[(i + 1) % 168], cells[(i + 2) % 168]];
      if (slice.every(c => c.hours >= 1)) {
        const hours = slice.reduce((s, c) => s + c.hours, 0), units = slice.reduce((s, c) => s + c.units, 0);
        if (units > 0) windows.push({day: Math.floor(i / 24), hour: i % 24, endDay: Math.floor(((i + 3) % 168) / 24),
          endHour: (i + 3) % 24, rate: units / hours, hours, units, repeated: slice.every(c => c.dates >= 2)});
      }
    }
    windows.sort((a, b) => b.rate - a.rate);
    // The existing all-days profile has no date attached. Keep it separate from the week grid.
    const legacy = Array.from({length: 24}, () => ({hours: 0, units: 0, rate: null}));
    const todayUTC = Math.floor(now / 86400) * 86400;
    (data.legacyHourly || []).forEach((c, utcHour) => {
      const hour = localParts(todayUTC + utcHour * 3600 + 1800).hour;
      legacy[hour].hours += c.hours; legacy[hour].units += c.units;
    });
    legacy.forEach(c => c.rate = c.hours >= .5 ? c.units / c.hours : null);
    return {cells, covered, latest, first, windows, legacy, warnings: data.warnings || []};
  }
  function cellText(day, hour, c) {
    const range = `${DAYS[day]} ${hh(hour)}–${hh(hour + 1)} Rome`;
    if (c.rate == null) return `${range}: not observed yet`;
    return `${range}: ${n(c.rate)} estimated units/hour; ${n(c.units)} units over ${n(c.hours)} watched hours on ${c.dates} distinct date${c.dates === 1 ? '' : 's'}.`;
  }
  function render(m, now = Date.now()/1000) {
    const max = Math.max(0, ...m.cells.map(c => c.rate || 0));
    const zoneName = new Intl.DateTimeFormat('en-GB', {timeZone: ZONE, timeZoneName:'shortOffset'}).formatToParts(new Date(now*1000)).find(p => p.type === 'timeZoneName')?.value || 'Rome time';
    let body = `<section class="sales-week"><div class="sales-week-title"><h3>When does this item sell?</h3><span class="tag">Europe/Rome · ${esc(zoneName)}</span></div>
      <p class="sales-week-sub">The whole week · estimated units sold per watched hour · last 28 days</p>
      <div class="week-legend"><span><i class="swatch unseen"></i>Not observed</span><span><i class="swatch zero"></i>Observed, no sales</span><span><i class="swatch low"></i>Lower</span><span><i class="swatch high"></i>Higher</span></div>
      <div class="week-scroll"><table class="week-grid" aria-label="Monday to Sunday hourly sales heatmap in Europe Rome time"><thead><tr><th scope="col">Rome</th>${Array.from({length:24},(_,h)=>`<th scope="col">${String(h).padStart(2,'0')}</th>`).join('')}</tr></thead><tbody>`;
    for (let day = 0; day < 7; day++) {
      body += `<tr><th scope="row">${DAYS[day].slice(0,3)}</th>`;
      for (let hour=0; hour<24; hour++) {
        const i=day*24+hour,c=m.cells[i];
        const level=c.rate==null?'unseen':c.rate===0?'zero':`level${Math.max(1,Math.ceil(Math.sqrt(c.rate/max)*5))}`;
        const text=cellText(day,hour,c);
        body+=`<td><button class="week-cell ${level}${c.hours>0&&c.hours<1?' thin':''}" data-week-cell="${i}" title="${esc(text)}" aria-label="${esc(text)}">${c.rate==null?'':c.rate===0?'·':n(c.rate)}</button></td>`;
      }
      body+='</tr>';
    }
    body+=`</tbody></table></div><div class="week-inspect" aria-live="polite">Hover, focus or click a square for its rate and observation coverage.</div>`;
    if (!m.latest) body+='<div class="detail-note">Weekday-by-hour history starts with the updated companion’s next hourly comparison. Older hour-of-day and daily totals cannot reconstruct this grid. Blank squares mean unobserved, not zero sales.</div>';
    else {
      const totalHours=m.cells.reduce((s,c)=>s+c.hours,0), best=m.windows[0];
      body+=`<p class="week-coverage">${m.covered} / 168 hour slots have at least 30 minutes observed · ${n(totalHours)} watched hours. Latest comparison: ${esc(new Date(m.latest*1000).toLocaleString('en-GB',{timeZone:ZONE}))} Rome.</p>`;
      if (now-m.latest>21600) body+='<div class="detail-note">This timeline is stale: the last observation is over 6 hours old. Refresh the companion before relying on its current pattern.</div>';
      if (best) {
        const span=`${DAYS[best.day]} ${hh(best.hour)}–${best.endDay!==best.day?DAYS[best.endDay]+' ':''}${hh(best.endHour)}`;
        body+=`<div class="detail-note"><strong>${best.repeated?'Busiest observed 3-hour window':'Early observed peak'}: ${esc(span)} Rome</strong> · ${n(best.rate)} estimated units/hour. ${best.repeated?'Observed across at least two dates per hour.':'Not a weekly pattern yet: it needs repeat observations on the same weekday.'} ${m.covered<168?'Unobserved hours cannot be compared.':''}</div>`;
      } else body+='<p>No supported peak yet. A candidate needs three consecutive hours with at least one watched hour each and some estimated sales.</p>';
    }
    body+='<p class="sales-week-sub">Market-wide estimates from the companion, not confirmed purchases or your personal sale probability. Counts are allocated across the interval between snapshots, so exact sale minutes are unknown. Rome’s daylight-saving time is handled automatically.</p>';
    if (m.warnings.length) body+=`<p class="bad">${esc(m.warnings.join(' '))}</p>`;
    if(m.legacy.some(c=>c.rate!=null)) {
      const peak=Math.max(1,...m.legacy.map(c=>c.rate||0));
      body+='<details class="legacy-hours" open><summary>Existing daily timeline · all weekdays combined</summary><p class="sales-week-sub">Older hourly observations remain usable here. Recent observations carry more weight. Displayed in Rome’s current offset; these aggregate buckets cannot be assigned to weekdays.</p><div class="daily-timeline">';
      m.legacy.forEach((c,h)=>body+=`<div class="daily-hour" title="${hh(h)} Rome: ${c.rate==null?'not observed':n(c.rate)+' estimated units/hour; '+n(c.hours)+' weighted hours'}"><div class="daily-bar ${c.rate==null?'unseen':''}" style="height:${c.rate==null?4:Math.max(2,c.rate/peak*80)}px"></div><span>${String(h).padStart(2,'0')}</span></div>`);
      body+='</div>';
      if(m.legacy.filter(c=>c.rate!=null).length>=12 && m.legacy.reduce((s,c)=>s+c.units,0)>=5) {
        let best=null;
        for(let h=0;h<24;h++) {
          const slice=[m.legacy[h],m.legacy[(h+1)%24],m.legacy[(h+2)%24]];
          if(slice.every(c=>c.rate!=null)) {
            const rate=slice.reduce((s,c)=>s+c.rate,0)/3;
            if(rate>0&&(!best||rate>best.rate))best={h,rate};
          }
        }
        if(best)body+=`<p class="sales-week-sub"><strong>All-days observed peak: ${hh(best.h)}–${hh(best.h+3)} Rome</strong> · ${n(best.rate)} estimated units/hour. This does not identify a particular weekday.</p>`;
      }
      body+='</details>';
    }
    return body+'</section>';
  }
  function mount(el,data) {
    if(!el)return;
    const m=model(data||{});el.innerHTML=render(m);
    function inspect(event) {
      const button=event.target.closest('[data-week-cell]');if(!button)return;
      const i=Number(button.dataset.weekCell);
      el.querySelector('.week-inspect').textContent=cellText(Math.floor(i/24),i%24,m.cells[i]);
    }
    el.addEventListener('click',inspect);el.addEventListener('focusin',inspect);el.addEventListener('mouseover',inspect);
  }
  function rangeStats(profile, start, end, now=Date.now()/1000) {
    if (!profile || profile.length!==48 || start<0 || start>23 || end<0 || end>24 || start===end) return null;
    const length=(end-start+24)%24 || 24;
    const midnight=Math.floor(now/86400)*86400;
    const offset=localParts(midnight).hour;
    let units=0, hours=0, rateSum=0, covered=0;
    for(let i=0;i<length;i++) {
      const utc=((start+i-offset)%24+24)%24, h=profile[utc], u=profile[utc+24];
      if(!Number.isFinite(h)||!Number.isFinite(u)||h<0||u<0)return null;
      hours+=h;units+=u;
      if(h>=.5){covered++;rateSum+=u/h;}
    }
    // Equal weight per clock hour avoids over-weighting frequently watched hours.
    return {rate:covered===length?rateSum/length:null, hours, units, covered, length};
  }
  const api={model,render,mount,localParts,rangeStats,DAYS,ZONE};
  if(typeof module!=='undefined'&&module.exports)module.exports=api;
  else root.SalesTimeline=api;
})(globalThis);
