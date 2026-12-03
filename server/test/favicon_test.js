const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const WEB = path.join(__dirname, '../web');
const paginas = fs.readdirSync(WEB).filter((f) => f.endsWith('.html'));

/** Largura e altura do PNG, lidas do IHDR (sem depender de biblioteca). */
function dimensoesPng(nome) {
  const b = fs.readFileSync(path.join(WEB, nome));
  assert.equal(b.subarray(0, 8).toString('hex'), '89504e470d0a1a0a', `${nome}: assinatura PNG`);
  return { largura: b.readUInt32BE(16), altura: b.readUInt32BE(20) };
}

test('todas as páginas apontam favicon quadrado, ícone do iOS e manifest', () => {
  assert.ok(paginas.length >= 20, 'páginas encontradas: ' + paginas.length);
  for (const pagina of paginas) {
    const t = fs.readFileSync(path.join(WEB, pagina), 'utf8');
    assert.match(t, /<link rel="icon" href="\/favicon\.ico"/, `${pagina}: favicon.ico`);
    assert.match(t, /<link rel="icon" href="\/icone-192\.png" sizes="192x192" type="image\/png">/, `${pagina}: PNG 192`);
    assert.match(t, /<link rel="apple-touch-icon" href="\/icone-180\.png" sizes="180x180">/, `${pagina}: apple-touch-icon`);
    assert.match(t, /<link rel="manifest" href="\/manifest\.webmanifest">/, `${pagina}: manifest`);
    assert.match(t, /<meta name="theme-color" content="#121318">/, `${pagina}: theme-color`);
    assert.doesNotMatch(t, /rel="icon"[^>]*\/logo\.png/, `${pagina}: não usa o logo largo como ícone`);
  }
});

test('ícones existem no tamanho certo e o .ico é válido', () => {
  assert.deepEqual(dimensoesPng('icone-48.png'), { largura: 48, altura: 48 });
  assert.deepEqual(dimensoesPng('icone-180.png'), { largura: 180, altura: 180 });
  assert.deepEqual(dimensoesPng('icone-192.png'), { largura: 192, altura: 192 });
  assert.deepEqual(dimensoesPng('icone-512.png'), { largura: 512, altura: 512 });

  const ico = fs.readFileSync(path.join(WEB, 'favicon.ico'));
  assert.equal(ico.readUInt16LE(0), 0, 'reservado');
  assert.equal(ico.readUInt16LE(2), 1, 'tipo ícone');
  assert.equal(ico.readUInt16LE(4), 1, 'uma imagem');
  assert.equal(ico[6], 48, 'largura');
  assert.equal(ico[7], 48, 'altura');
  assert.equal(ico.readUInt32LE(14), ico.length - 22, 'tamanho do PNG embutido');
  assert.equal(ico.subarray(22, 30).toString('hex'), '89504e470d0a1a0a', 'PNG dentro do .ico');
});

test('manifest traz nome, cores e ícones 192/512, inclusive maskable', () => {
  const m = JSON.parse(fs.readFileSync(path.join(WEB, 'manifest.webmanifest'), 'utf8'));
  assert.equal(m.name, 'DiakoHub');
  assert.equal(m.short_name, 'DiakoHub');
  assert.equal(m.start_url, '/');
  assert.equal(m.display, 'standalone');
  assert.equal(m.theme_color, '#121318');
  const icones = m.icons.map((i) => `${i.sizes} ${i.purpose || 'any'} ${i.src}`);
  assert.ok(icones.includes('192x192 any /icone-192.png'), icones.join(' | '));
  assert.ok(icones.includes('512x512 any /icone-512.png'), icones.join(' | '));
  assert.ok(icones.includes('512x512 maskable /icone-512.png'), icones.join(' | '));
});

test('servidor entrega o manifest com o tipo correto', () => {
  const app = fs.readFileSync(path.join(__dirname, '../lib/app.dart'), 'utf8');
  assert.match(app, /'\/manifest\.webmanifest'/);
  assert.match(app, /application\/manifest\+json/);
});
