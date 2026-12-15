// All report data stays in the current tab.
window.downloadStressReport = async function (payload) {
  const {name, blocks} = JSON.parse(payload);
  const now = new Date();
  const date = [now.getFullYear(), now.getMonth()+1, now.getDate()]
    .map(n => String(n).padStart(2,'0')).join('-');
  const id = crypto.getRandomValues(new Uint32Array(3)).join('-');
  const pdf = await PDFLib.PDFDocument.create();
  pdf.setTitle('Stress Screening Report');
  const regular = await pdf.embedFont(PDFLib.StandardFonts.Helvetica);
  const bold = await pdf.embedFont(PDFLib.StandardFonts.HelveticaBold);
  let page, y;
  function space(height) {
    if (!page || y-height < 44) {
      page = pdf.addPage([595,842]); y=796;
    }
  }
  async function paragraph(text, size=11, font=regular) {
    // Use the browser's Unicode shaping for names outside the PDF base font.
    let unicode=false;
    try { font.encodeText(text); } catch { unicode=true; }
    const canvas=document.createElement('canvas');
    const ctx=canvas.getContext('2d');
    ctx.font=size+'px sans-serif';
    const width=s=>unicode ? ctx.measureText(s).width : font.widthOfTextAtSize(s,size);
    const lines=[];
    let current='';
    for(const word of text.split(/\s+/)) {
      if(current && width(current+' '+word)>505) {lines.push(current); current='';}
      for(const ch of word) {
        if(width(current+ch)>505) {lines.push(current);current='';}
        current+=ch;
      }
      current+=' ';
    }
    if(current) lines.push(current.trimEnd());
    for(const s of lines) {
      space(size+5);
      if(unicode) {
        canvas.width=1530;canvas.height=(size+8)*3;
        ctx.scale(3,3);ctx.font=size+'px sans-serif';ctx.fillText(s,0,size+1);
        const image=await pdf.embedPng(canvas.toDataURL('image/png'));
        page.drawImage(image,{x:45,y:y-7,width:510,height:size+8});
      } else { page.drawText(s.trimEnd(),{x:45,y,size,font}); }
      y-=size+5;
    }
  }
  space(60);
  await paragraph('Stress Screening Report',22,bold);
  await paragraph('Report ID: '+id);
  await paragraph('Date and time: '+date+' '+now.toTimeString().split(' GMT')[0]+' (local)');
    const palette = {
    green: PDFLib.rgb(0.12, 0.43, 0.24),
    amber: PDFLib.rgb(0.70, 0.43, 0.02),
    red: PDFLib.rgb(0.72, 0.15, 0.17),
    track: PDFLib.rgb(0.91, 0.92, 0.93),
  };

  function colour(label) {
    if (label === 'higher' || label === 'main concern') return palette.red;
    if (label === 'moderate' || label === 'possible concern') {
      return palette.amber;
    }
    return palette.green;
  }

  function legend(kind) {
    const general = kind === 'general';
    const entries = general
      ? ['0–31 lower', '38–63 moderate', '69–100 higher']
      : ['0–37 not a concern', '38–62 possible concern', '63–100 main concern'];

    space(32);
    page.drawText(general ? 'General stress' : 'Work scores', {
      x: 45, y, font: bold, size: 9,
    });
    y -= 12;

    entries.forEach((entry, i) => {
      const x = 45 + i * 166;
      page.drawRectangle({
        x, y: y - 1, width: 8, height: 8,
        color: [palette.green, palette.amber, palette.red][i],
      });
      page.drawText(entry, { x: x + 12, y, font: regular, size: 9 });
    });
    y -= 14;
  }

  function drawBar(row) {
    space(27);
    const basis = `based on ${row.count} question${row.count === 1 ? '' : 's'}`;
    page.drawText(row.name, { x: 45, y, font: bold, size: 9 });
    page.drawText(`${row.score} · ${row.label} · ${basis}`, {
      x: 249, y, font: regular, size: 9,
    });

    const barY = y - 8;
    const width = 505;
    page.drawRectangle({
      x: 45, y: barY, width, height: 4, color: palette.track,
    });
    if (row.score > 0) {
      page.drawRectangle({
        x: 45, y: barY, width: width * row.score / 100,
        height: 4, color: colour(row.label),
      });
    }
    y -= 23;
  }

  // Canvas preserves spacing and shapes Unicode text, including Persian.
  // Lines are drawn in logical order, with no trimming or word substitution.
  async function verbatim(value) {
    const canvas = document.createElement('canvas');
    const scale = 3;
    const width = 505;
    const height = 18;
    canvas.width = width * scale;
    canvas.height = height * scale;

    const ctx = canvas.getContext('2d');
    ctx.scale(scale, scale);
    ctx.font = '11px sans-serif';

    async function drawLine(content) {
      space(height);
      ctx.clearRect(0, 0, width, height);

      if (content.length > 0) {
        const rtl = /^[\s\d\p{P}]*[\u0590-\u08FF]/u.test(content);
        ctx.direction = rtl ? 'rtl' : 'ltr';
        ctx.textAlign = rtl ? 'right' : 'left';
        ctx.fillStyle = '#171717';
        ctx.fillText(content, rtl ? width : 0, 13);
        const image = await pdf.embedPng(canvas.toDataURL('image/png'));
        page.drawImage(image, { x: 45, y: y - 5, width, height });
      }
      y -= height;
    }

    const segmenter = new Intl.Segmenter(undefined, { granularity: 'grapheme' });
    for (const originalLine of value.split(/\r\n|\r|\n/)) {
      let current = '';
      for (const { segment } of segmenter.segment(originalLine)) {
        if (current && ctx.measureText(current + segment).width > width - 2) {
          await drawLine(current);
          current = '';
        }
        current += segment;
      }
      await drawLine(current);
    }
  }
    for (const b of blocks) {
    if (b.pageBreak) {
      page = undefined;
      space(60);
    }
    else if (b.legend) {
      legend(b.legend);
    }
    else if (b.bar) {
      drawBar(b.bar);
    }
    else if (Object.prototype.hasOwnProperty.call(b, 'verbatim')) {
      await verbatim(b.verbatim);
    }
    else if (b.heading) {
      space(52);
      y -= 8;
      await paragraph(b.heading, 14, bold);
    }
    else if(b.text) {await paragraph(b.text);}
    else {
      const xs=b.rows[0].length===4 ? [45,234,302,450] : [45,303,385];
      for(const [i,row] of b.rows.entries()) {
        space(19);
        row.forEach((cell,j)=>page.drawText(cell,{x:xs[j],y,size:10,font:i===0?bold:regular}));
        page.drawLine({start:{x:45,y:y-4},end:{x:550,y:y-4},thickness:0.4,color:PDFLib.rgb(.8,.8,.8)});
        y-=19;
      }
    }
  }
  pdf.getPages().forEach((p,i)=>p.drawText('Page '+(i+1)+' of '+pdf.getPageCount(),{x:470,y:24,size:9,font:regular}));
  const url=URL.createObjectURL(new Blob([await pdf.save()],{type:'application/pdf'}));
  const a=document.createElement('a');
  a.href=url;
  a.download='StressReport_'+name.trim().split(/\s+/).pop().replace(/[<>:"/\\|?*\x00-\x1f]/g,'_')+'_'+date+'.pdf';
  document.body.append(a);a.click();a.remove();
  setTimeout(()=>URL.revokeObjectURL(url),60000);
};
