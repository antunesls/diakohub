// "+ Agenda" de um culto escalado, usado pela Minha Escala e pela página do convidado.
// Um evento de 2 horas por culto, em UTC (Brasília = UTC−3, sem horário de verão).
(function (raiz) {
  const utc = (d) => d.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}/, '');
  function horario(c) {
    const [ano, mes, dia] = c.data.split('-').map(Number);
    const [h, m] = c.hora.split(':').map(Number);
    const inicio = new Date(Date.UTC(ano, mes - 1, dia, h + 3, m || 0));
    return { inicio: utc(inicio), fim: utc(new Date(inicio.getTime() + 2 * 3600 * 1000)) };
  }

  const ehAndroid = () => /Android/i.test(navigator.userAgent || '');

  // O app do Google Agenda no Android não abre .ics; este link abre o evento já preenchido.
  function linkGoogle(c, titulo, igreja) {
    const { inicio, fim } = horario(c);
    const q = new URLSearchParams({ action: 'TEMPLATE', text: titulo, dates: `${inicio}/${fim}`, details: igreja });
    return 'https://calendar.google.com/calendar/render?' + q;
  }

  // Convite .ics feito aqui no celular (nada sai do aparelho). DTSTAMP e horário em UTC: TZID sem
  // VTIMEZONE e evento sem DTSTAMP fazem Outlook, Calendário do Windows e iPhone recusarem o arquivo.
  function textoIcs(cultos, tituloDe, igreja) {
    const esc = (s) => s.replace(/[\\;,]/g, (m) => '\\' + m).replace(/\n/g, '\\n');
    const agora = utc(new Date());
    const linhas = ['BEGIN:VCALENDAR', 'VERSION:2.0', 'PRODID:-//DiakoNews//Minha escala//PT', 'CALSCALE:GREGORIAN', 'METHOD:PUBLISH'];
    for (const c of cultos) {
      const { inicio, fim } = horario(c);
      linhas.push('BEGIN:VEVENT', `UID:escala-${c.data}-${c.hora.replace(':', '')}@diakonews`,
        `DTSTAMP:${agora}`, `DTSTART:${inicio}`, `DTEND:${fim}`,
        `SUMMARY:${esc(tituloDe(c))}`, `DESCRIPTION:${esc(igreja)}`, 'END:VEVENT');
    }
    linhas.push('END:VCALENDAR');
    return linhas.join('\r\n') + '\r\n';
  }

  function baixarIcs(cultos, arquivo, tituloDe, igreja) {
    const blob = new Blob([textoIcs(cultos, tituloDe, igreja)], { type: 'text/calendar;charset=utf-8' });
    const a = Object.assign(document.createElement('a'), { href: URL.createObjectURL(blob), download: arquivo });
    document.body.append(a);
    a.click();
    a.remove();
  }

  const api = { ehAndroid, linkGoogle, textoIcs, baixarIcs };
  if (typeof module !== 'undefined') module.exports = api;
  else raiz.AgendaCulto = api;
})(this);
