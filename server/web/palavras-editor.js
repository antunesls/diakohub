'use strict';
// Editor da Palavra em forma de documento ("Folha"). O servidor guarda um texto com marcas
// (# tópico, **frase**, [Imagem: legenda]); aqui ele vira blocos editáveis, sem marcas à vista.
// As regras do texto são testáveis no Node; achar versículos continua com o servidor.

const folhaPalavra = (() => {
  let serial = 0;
  const novoId = () => 'b' + (++serial);

  /** Livros na ordem do diako_core: nome, abreviação e número de capítulos. */
  const LIVROS = [
    ['Gênesis', 'Gn', 50], ['Êxodo', 'Êx', 40], ['Levítico', 'Lv', 27], ['Números', 'Nm', 36], ['Deuteronômio', 'Dt', 34],
    ['Josué', 'Js', 24], ['Juízes', 'Jz', 21], ['Rute', 'Rt', 4], ['1 Samuel', '1Sm', 31], ['2 Samuel', '2Sm', 24],
    ['1 Reis', '1Rs', 22], ['2 Reis', '2Rs', 25], ['1 Crônicas', '1Cr', 29], ['2 Crônicas', '2Cr', 36], ['Esdras', 'Ed', 10],
    ['Neemias', 'Ne', 13], ['Ester', 'Et', 10], ['Jó', 'Jó', 42], ['Salmos', 'Sl', 150], ['Provérbios', 'Pv', 31],
    ['Eclesiastes', 'Ec', 12], ['Cânticos', 'Ct', 8], ['Isaías', 'Is', 66], ['Jeremias', 'Jr', 52], ['Lamentações', 'Lm', 5],
    ['Ezequiel', 'Ez', 48], ['Daniel', 'Dn', 12], ['Oséias', 'Os', 14], ['Joel', 'Jl', 3], ['Amós', 'Am', 9],
    ['Obadias', 'Ob', 1], ['Jonas', 'Jn', 4], ['Miquéias', 'Mq', 7], ['Naum', 'Na', 3], ['Habacuque', 'Hc', 3],
    ['Sofonias', 'Sf', 3], ['Ageu', 'Ag', 2], ['Zacarias', 'Zc', 14], ['Malaquias', 'Ml', 4],
    ['Mateus', 'Mt', 28], ['Marcos', 'Mc', 16], ['Lucas', 'Lc', 24], ['João', 'Jo', 21], ['Atos', 'At', 28],
    ['Romanos', 'Rm', 16], ['1 Coríntios', '1Co', 16], ['2 Coríntios', '2Co', 13], ['Gálatas', 'Gl', 6], ['Efésios', 'Ef', 6],
    ['Filipenses', 'Fp', 4], ['Colossenses', 'Cl', 4], ['1 Tessalonicenses', '1Ts', 5], ['2 Tessalonicenses', '2Ts', 3],
    ['1 Timóteo', '1Tm', 6], ['2 Timóteo', '2Tm', 4], ['Tito', 'Tt', 3], ['Filemom', 'Fm', 1], ['Hebreus', 'Hb', 13],
    ['Tiago', 'Tg', 5], ['1 Pedro', '1Pe', 5], ['2 Pedro', '2Pe', 3], ['1 João', '1Jo', 5], ['2 João', '2Jo', 1],
    ['3 João', '3Jo', 1], ['Judas', 'Jd', 1], ['Apocalipse', 'Ap', 22],
  ];
  const MAIOR_CAPITULO = 176; // Salmo 119

  /** Monta a referência do botão "Inserir versículo" ("Lc 15.11-13"); lança o que corrigir. */
  function montarReferencia(livro, capitulo, de, ate) {
    const l = LIVROS[livro];
    if (!l) throw new Error('Escolha o livro.');
    const inteiro = (v) => (/^\d+$/.test(String(v).trim()) ? Number(v) : 0);
    const c = inteiro(capitulo), i = inteiro(de), f = String(ate ?? '').trim() ? inteiro(ate) : i;
    if (!c) throw new Error('Escreva o capítulo.');
    if (c > l[2]) throw new Error(l[2] === 1 ? `${l[0]} só tem 1 capítulo.` : `${l[0]} tem ${l[2]} capítulos.`);
    if (!i) throw new Error('Escreva o versículo.');
    if (!f || f < i) throw new Error('O último versículo precisa vir depois do primeiro.');
    if (f > MAIOR_CAPITULO) throw new Error('Confira o número do versículo.');
    return `${l[1]} ${c}.${i}${f > i ? '-' + f : ''}`;
  }

  /** "# A mesa (10 min)" -> título e minutos (a mesma regra do servidor). */
  function lerTopico(linha) {
    const t = linha.trim().replace(/^#+\s*/, '');
    const m = t.match(/\s*[([]\s*(\d{1,3})\s*min(?:utos?)?\s*[)\]]\s*$/i);
    return m ? { titulo: t.slice(0, m.index).trim(), min: Number(m[1]) || null } : { titulo: t, min: null };
  }

  function lerTexto(texto) {
    const blocos = [];
    let paragrafo = [];
    const fechar = () => {
      const bruto = paragrafo.join(' ').replace(/\s+/g, ' ').trim();
      paragrafo = [];
      if (!bruto) return;
      const legendas = [];
      const semMarcas = bruto.replace(/\[\s*imagem\s*:\s*([^\]]*?)\s*\]/gi, (_, l) => {
        if (l) legendas.push(l);
        return ' ';
      });
      const t = semMarcas === bruto ? bruto : semMarcas.replace(/\s+/g, ' ').replace(/ ([.,;:!?])/g, '$1').trim();
      if (t) blocos.push({ id: novoId(), tipo: 'texto', texto: t });
      for (const legenda of legendas) blocos.push({ id: novoId(), tipo: 'imagem', legenda });
    };
    for (const linha of texto.replace(/\r\n?/g, '\n').split('\n')) {
      const l = linha.trim();
      if (l.startsWith('#')) {
        fechar();
        const t = lerTopico(l);
        if (t.titulo) blocos.push({ id: novoId(), tipo: 'topico', ...t });
      } else if (!l) fechar();
      else paragrafo.push(l);
    }
    fechar();
    return blocos.length ? blocos : [{ id: novoId(), tipo: 'texto', texto: '' }];
  }

  function escreverTexto(blocos) {
    return blocos.map((b) => {
      if (b.tipo === 'imagem') return `[Imagem: ${b.legenda}]`;
      if (b.tipo === 'texto') return b.texto.replace(/\s+/g, ' ').trim();
      return b.titulo.trim() ? `# ${b.titulo.trim()}${b.min ? ` (${b.min} min)` : ''}` : '';
    }).filter(Boolean).join('\n\n');
  }

  /** Texto com **marcas** -> texto limpo e as faixas destacadas. */
  function separar(bruto) {
    const faixas = [];
    let limpo = '';
    let pos = 0;
    for (const m of bruto.matchAll(/\*\*([^]+?)\*\*/g)) {
      limpo += bruto.slice(pos, m.index);
      faixas.push([limpo.length, limpo.length + m[1].length]);
      limpo += m[1];
      pos = m.index + m[0].length;
    }
    return { limpo: limpo + bruto.slice(pos), faixas };
  }

  function juntar(limpo, faixas) {
    let r = '';
    let pos = 0;
    for (let [a, b] of [...faixas].sort((x, y) => x[0] - y[0])) {
      a = Math.max(a, pos);
      while (a < b && /\s/.test(limpo[a])) a++;
      while (b > a && /\s/.test(limpo[b - 1])) b--;
      if (b <= a) continue;
      r += limpo.slice(pos, a) + '**' + limpo.slice(a, b) + '**';
      pos = b;
    }
    return r + limpo.slice(pos);
  }

  /** Destaca o trecho entre a e b; se já houver destaque ali, tira. */
  function alternarDestaque(bruto, a, b) {
    const { limpo, faixas } = separar(bruto);
    const outras = faixas.filter(([x, y]) => !(x < b && y > a));
    return juntar(limpo, outras.length < faixas.length ? outras : [...outras, [a, b]]);
  }

  /** Início e fim de cada frase ("Lc 15.20" não termina frase). */
  function frasesDe(limpo) {
    return [...limpo.matchAll(/[^]+?(?:[.!?]+["”’)]*(?=\s|$)\s*|$)/g)]
      .filter((m) => m[0].trim()).map((m) => [m.index, m.index + m[0].length]);
  }

  /** Põe a [referencia] na posição [pos] do parágrafo, entre parênteses quando há texto em volta. */
  function porReferencia(bruto, pos, referencia) {
    const { limpo, faixas } = separar(bruto);
    if (!limpo.trim()) return { texto: referencia, cursor: referencia.length };
    // Dentro de um destaque, a referência vai para depois dele: a frase do telão fica inteira.
    const dentro = faixas.find(([a, b]) => pos > a && pos < b);
    const p = dentro ? dentro[1] : Math.min(pos, limpo.length);
    const antes = limpo.slice(0, p);
    const depois = limpo.slice(p);
    const aberto = /\([^)]*$/.test(antes);
    const novo = (antes && !/[\s(]$/.test(antes) ? ' ' : '') + (aberto ? referencia : `(${referencia})`) + (/^[\p{L}\d(]/u.test(depois) ? ' ' : '');
    return {
      texto: juntar(antes + novo + depois, faixas.map(([a, b]) => (a >= p ? [a + novo.length, b + novo.length] : [a, b]))),
      cursor: p + novo.trimEnd().length,
    };
  }

  const chaveRef = (s) => s.trim().replace(/\s+/g, ' ');

  /** Onde estão, no texto, as referências que o servidor achou. */
  function acharEscritas(limpo, originais) {
    const achadas = [];
    for (const o of [...originais].sort((a, b) => b.length - a.length)) {
      const padrao = o.split(' ').map((p) => p.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')).join('\\s+');
      for (const m of limpo.matchAll(new RegExp(`(?<![\\p{L}\\d])${padrao}(?![\\p{L}\\d]|\\s*[-–,.:]\\s*\\d)`, 'gu'))) {
        const fim = m.index + m[0].length;
        if (!achadas.some((x) => x.inicio < fim && x.fim > m.index)) achadas.push({ inicio: m.index, fim, chave: o });
      }
    }
    return achadas.sort((a, b) => a.inicio - b.inicio);
  }

  /** O documento na tela. [opcoes]: gravar(blocos, chave), imagem(bloco) -> elemento, colarImagem(arquivos). */
  class Editor {
    constructor(raiz, opcoes) {
      this.raiz = raiz;
      this.opcoes = opcoes;
      this.blocos = lerTexto('');
      this.situacoes = new Map();
      this.cursor = null;
      raiz.contentEditable = 'true';
      raiz.addEventListener('input', (e) => { if (!e.isComposing) this.agendar(); });
      raiz.addEventListener('compositionend', () => this.agendar());
      raiz.addEventListener('blur', () => this.ler());
      raiz.addEventListener('paste', (e) => this.colar(e));
      raiz.addEventListener('drop', (e) => {
        if (!e.dataTransfer.files.length) return;
        e.preventDefault();
        this.ler();
        opcoes.colarImagem(e.dataTransfer.files);
      });
      document.addEventListener('selectionchange', () => this.pegarCursor());
    }

    /** Abre outro texto. */
    definir(blocos) {
      clearTimeout(this.espera);
      this.blocos = blocos;
      this.cursor = null;
      this.desenhar();
    }

    texto() { return escreverTexto(this.blocos); }

    agendar() {
      clearTimeout(this.espera);
      this.espera = setTimeout(() => this.ler(), 350);
    }

    elementoDe(b) {
      let n;
      if (b.tipo === 'imagem') {
        n = this.opcoes.imagem(b);
        n.contentEditable = 'false';
      } else if (b.tipo === 'topico') {
        n = document.createElement('h2');
        n.append(b.titulo || document.createElement('br'));
        if (b.min) n.dataset.min = b.min;
      } else {
        n = document.createElement('p');
        if (b.texto) this.enfeitar(n, b.texto);
        else {
          n.className = 'palavra-linha-vazia';
          n.append(document.createElement('br'));
        }
      }
      n.dataset.id = b.id;
      return n;
    }

    enfeitar(n, bruto) {
      const { limpo, faixas } = separar(bruto);
      const refs = acharEscritas(limpo, this.situacoes.keys());
      const cortes = [...new Set([0, limpo.length, ...faixas.flat(), ...refs.flatMap((r) => [r.inicio, r.fim])])].sort((a, b) => a - b);
      for (let i = 1; i < cortes.length; i++) {
        const [a, b] = [cortes[i - 1], cortes[i]];
        let parte = document.createTextNode(limpo.slice(a, b));
        const embrulhar = (tag) => {
          const e = document.createElement(tag);
          e.append(parte);
          parte = e;
          return e;
        };
        const r = refs.find((x) => x.inicio <= a && x.fim >= b);
        if (r) {
          const m = embrulhar('mark');
          m.className = 'palavra-ref ' + this.situacoes.get(r.chave);
          m.dataset.ref = r.chave;
        }
        if (faixas.some(([x, y]) => x <= a && y >= b)) embrulhar('b');
        n.append(parte);
      }
    }

    /** Atualiza só os blocos que mudaram, sem tirar o cursor do lugar. */
    desenhar() {
      const c = document.activeElement === this.raiz ? this.pegarCursor() : null;
      const novos = this.blocos.map((b) => this.elementoDe(b));
      const atuais = [...this.raiz.childNodes];
      let mexeu = false;
      for (let i = 0; i < Math.max(novos.length, atuais.length); i++) {
        if (atuais[i] && novos[i] && atuais[i].isEqualNode(novos[i])) continue;
        mexeu = true;
        if (!novos[i]) atuais[i].remove();
        else if (!atuais[i]) this.raiz.append(novos[i]);
        else atuais[i].replaceWith(novos[i]);
      }
      if (mexeu && c) this.porCursor(c);
    }

    /** Lê o que está na tela para os blocos. */
    ler() {
      clearTimeout(this.espera);
      const antigos = new Map(this.blocos.map((b) => [b.id, b]));
      const vistos = new Set();
      const novos = [];
      for (const n of this.raiz.childNodes) {
        // Ao dividir um parágrafo o navegador repete o data-id: o segundo ganha outro.
        let id = n.dataset?.id;
        if (!id || vistos.has(id)) id = novoId();
        if (n.dataset) n.dataset.id = id;
        vistos.add(id);
        const antigo = antigos.get(id);
        if (n.nodeName === 'FIGURE') {
          if (antigo) novos.push(antigo);
          continue;
        }
        let limpo = '';
        const faixas = [];
        const andar = (x, forte) => {
          if (x.nodeType === 3) {
            const t = x.data.replace(/\u00a0/g, ' ').replace(/\*\*/g, '');
            const ultima = faixas.at(-1);
            if (forte && t && ultima && ultima[1] === limpo.length) ultima[1] += t.length;
            else if (forte && t) faixas.push([limpo.length, limpo.length + t.length]);
            limpo += t;
          } else if (x.nodeName === 'BR') {
            if (x.nextSibling || x.previousSibling) limpo += '\n';
          } else x.childNodes.forEach((y) => andar(y, forte || x.nodeName === 'B'));
        };
        andar(n, false);
        if (/^H[1-6]$/.test(n.nodeName)) novos.push({ id, tipo: 'topico', titulo: limpo.replace(/\s*\n\s*/g, ' '), min: antigo?.min ?? null });
        else if (/^#+\s*[^\s#]/.test(limpo)) novos.push({ id, tipo: 'topico', ...lerTopico(limpo) });
        else novos.push({ id, tipo: 'texto', texto: juntar(limpo.replace(/\n{2,}/g, '\n'), faixas) });
      }
      if (!novos.length) novos.push({ id: novoId(), tipo: 'texto', texto: '' });
      if (JSON.stringify(novos) === JSON.stringify(this.blocos)) this.desenhar();
      else this.opcoes.gravar(novos, 'texto');
    }

    posicao(no, desloc) {
      if (no === this.raiz || !this.raiz.contains(no)) return null;
      let bloco = no;
      while (bloco.parentNode !== this.raiz) bloco = bloco.parentNode;
      const r = document.createRange();
      r.selectNodeContents(bloco);
      r.setEnd(no, desloc);
      return { i: [...this.raiz.childNodes].indexOf(bloco), o: r.toString().length };
    }

    /** Guarda onde está o cursor (vale depois, com uma janela aberta por cima). */
    pegarCursor() {
      const s = getSelection();
      if (!s.rangeCount) return null;
      const r = s.getRangeAt(0);
      const a = this.posicao(r.startContainer, r.startOffset);
      const f = this.posicao(r.endContainer, r.endOffset);
      if (!a || !f) return null;
      this.cursor = { a, f };
      return this.cursor;
    }

    porCursor({ a, f }) {
      const ponto = ({ i, o }) => {
        const b = this.raiz.childNodes[i];
        if (!b) return null;
        const w = document.createTreeWalker(b, NodeFilter.SHOW_TEXT);
        let ultimo = null;
        while (w.nextNode()) {
          ultimo = w.currentNode;
          if (o <= ultimo.length) return [ultimo, o];
          o -= ultimo.length;
        }
        return ultimo ? [ultimo, ultimo.length] : [b, 0];
      };
      const x = ponto(a);
      const y = ponto(f);
      if (x && y) getSelection().setBaseAndExtent(x[0], x[1], y[0], y[1]);
    }

    focar(id, { tudo = false, em = Infinity } = {}) {
      const i = this.blocos.findIndex((b) => b.id === id);
      if (i < 0) return;
      this.raiz.focus({ preventScroll: true });
      this.porCursor({ a: { i, o: tudo ? 0 : em }, f: { i, o: em } });
      this.raiz.childNodes[i].scrollIntoView({ block: 'nearest' });
    }

    /** Índice do bloco onde está o cursor (ou esteve por último). */
    indiceAtual() {
      const i = this.cursor ? this.cursor.f.i : this.blocos.length - 1;
      return Math.min(i, this.blocos.length - 1);
    }

    /** Põe blocos depois do atual (no lugar dele, se for um parágrafo vazio). */
    inserirBlocos(novos) {
      const i = this.indiceAtual();
      const b = this.blocos[i];
      const vazio = b.tipo === 'texto' && !b.texto.trim();
      this.opcoes.gravar([...this.blocos.slice(0, vazio ? i : i + 1), ...novos, ...this.blocos.slice(i + 1)], '');
    }

    inserirTopico() {
      this.ler();
      const t = { id: novoId(), tipo: 'topico', titulo: 'Novo tópico', min: 5 };
      this.inserirBlocos([t]);
      this.focar(t.id, { tudo: true });
    }

    inserirImagem(legenda) {
      this.ler();
      this.inserirBlocos([{ id: novoId(), tipo: 'imagem', legenda }]);
    }

    /** Devolve os blocos com a referência onde está o cursor, e onde ele fica depois. */
    comReferencia(referencia) {
      const i = this.indiceAtual();
      const b = this.blocos[i];
      if (b.tipo !== 'texto') {
        const novo = { id: novoId(), tipo: 'texto', texto: referencia };
        return { blocos: [...this.blocos.slice(0, i + 1), novo, ...this.blocos.slice(i + 1)], id: novo.id, em: referencia.length };
      }
      const r = porReferencia(b.texto, this.cursor ? this.cursor.f.o : Infinity, referencia);
      return { blocos: this.blocos.map((x) => (x === b ? { ...b, texto: r.texto } : x)), id: b.id, em: r.cursor };
    }

    /** Destaca a seleção ou, sem seleção, a frase onde está o cursor. False se não havia onde. */
    destacar() {
      this.ler();
      const c = this.cursor;
      if (!c) return false;
      let mudou = false;
      const novos = this.blocos.map((b, i) => {
        if (b.tipo !== 'texto' || i < c.a.i || i > c.f.i) return b;
        const { limpo } = separar(b.texto);
        let a = i === c.a.i ? c.a.o : 0;
        let f = i === c.f.i ? c.f.o : limpo.length;
        if (a === f && c.a.i === c.f.i) [a, f] = frasesDe(limpo).find(([x, y]) => a >= x && a <= y) || [0, 0];
        if (!limpo.slice(a, f).trim()) return b;
        mudou = true;
        return { ...b, texto: alternarDestaque(b.texto, a, f) };
      });
      if (mudou) this.opcoes.gravar(novos, '');
      return mudou;
    }

    colar(e) {
      const texto = e.clipboardData.getData('text/plain');
      e.preventDefault();
      if (!texto) {
        if (!e.clipboardData.files.length) return;
        this.ler();
        this.opcoes.colarImagem(e.clipboardData.files);
        return;
      }
      if (!/\n/.test(texto.trim())) {
        document.execCommand('insertText', false, texto.trim() ? texto.replace(/\s*\n\s*/g, ' ') : ' ');
        return;
      }
      if (!getSelection().isCollapsed) document.execCommand('delete');
      this.ler();
      // Colagem sem linha em branco: cada linha é um parágrafo.
      const vindos = lerTexto(/\n\s*\n/.test(texto) ? texto : texto.replace(/\r?\n/g, '\n\n'));
      const i = this.indiceAtual();
      const b = this.blocos[i];
      let antes = [b];
      let depois = [];
      if (b.tipo === 'texto') {
        const { limpo, faixas } = separar(b.texto);
        const o = this.cursor ? this.cursor.f.o : limpo.length;
        const t1 = juntar(limpo.slice(0, o), faixas.filter((f) => f[0] < o).map(([x, y]) => [x, Math.min(y, o)]));
        const t2 = juntar(limpo.slice(o), faixas.filter((f) => f[1] > o).map(([x, y]) => [Math.max(0, x - o), y - o]));
        antes = t1.trim() ? [{ ...b, texto: t1 }] : [];
        depois = t2.trim() ? [{ id: novoId(), tipo: 'texto', texto: t2.trimStart() }] : [];
      }
      this.opcoes.gravar([...this.blocos.slice(0, i), ...antes, ...vindos, ...depois, ...this.blocos.slice(i + 1)], '');
      this.focar(vindos.at(-1).id);
    }
  }

  return {
    LIVROS, montarReferencia, lerTopico, lerTexto, escreverTexto, separar, juntar, alternarDestaque, frasesDe, porReferencia, chaveRef, acharEscritas, Editor,
  };
})();

if (typeof module !== 'undefined' && module.exports) module.exports = folhaPalavra;
