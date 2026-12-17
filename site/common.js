/* Funções compartilhadas por todas as páginas */
const CFG = window.FESTIVAL_CONFIG;
const sb = window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_ANON_KEY);

const CATEGORIAS = {
  comecei_ontem: 'Comecei ontem',
  ja_sou_da_galera: 'Já sou da galera',
  sapatilha_de_ouro: 'Sapatilha de ouro',
  semente: 'Semente (Kids)',
  broto: 'Broto (Kids)',
};
const CATEGORIAS_ADULTAS = ['comecei_ontem', 'ja_sou_da_galera', 'sapatilha_de_ouro'];

// Rankings: categorias adultas separadas em masculino e feminino; Semente e Broto são únicos.
// Chave: 'comecei_ontem.M', 'comecei_ontem.F', ..., 'semente', 'broto'. divisao = 'M' | 'F' | 'U'.
const RANKINGS = {};
for (const [cat, nome] of Object.entries(CATEGORIAS)) {
  if (CATEGORIAS_ADULTAS.includes(cat)) {
    RANKINGS[cat + '.M'] = { cat, div: 'M', nome: nome + ' · Masculino' };
    RANKINGS[cat + '.F'] = { cat, div: 'F', nome: nome + ' · Feminino' };
  } else RANKINGS[cat] = { cat, div: 'U', nome };
}
function chaveRanking(cat, sexo) { return CATEGORIAS_ADULTAS.includes(cat) ? cat + '.' + sexo : cat; }
// aplica o filtro de um ranking numa consulta às views ranking_etapa / ranking_geral
function filtroRanking(q, chave) { const r = RANKINGS[chave]; return q.eq('ranking', r.cat).eq('divisao', r.div); }

const CORES = {
  branco: { nome: 'Branco', hex: '#f4f4f4', pts: 15 },
  amarelo: { nome: 'Amarelo', hex: '#f5d327', pts: 20 },
  verde: { nome: 'Verde', hex: '#3fae49', pts: 25 },
  azul: { nome: 'Azul', hex: '#2f6fd1', pts: 30 },
  vermelho: { nome: 'Vermelho', hex: '#d93a2b', pts: 35 },
  preto: { nome: 'Preto', hex: '#111111', pts: 40 },
  dourado: { nome: 'Dourado', hex: '#c9a227', pts: 45 },
  desafio: { nome: 'Desafio', hex: '#F09917', pts: null },
};

const TIPOS = {
  normal: 'Normal',
  kids: 'Kids',
  monte: 'Desafio Montê',
  slab: 'Desafio Slab',
  bote: 'Desafio Bote',
  fit: 'Desafio Fit',
  modulo_no_chao: 'Desafio Módulo no chão',
};
const PONTOS_TIPO = { monte: 40, slab: 40, fit: 35, modulo_no_chao: 35 };

const RESULTADOS = { top1: 'TOP na 1ª', top2: 'TOP na 2ª', parcial: 'Sem TOP' };

function $(sel, root = document) { return root.querySelector(sel); }
function $all(sel, root = document) { return [...root.querySelectorAll(sel)]; }

function pts(n) {
  return Number(n || 0).toLocaleString('pt-BR', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
}

function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
}

function corChip(cor) {
  const c = CORES[cor] || CORES.desafio;
  return `<span class="chip" style="--c:${c.hex}"></span>${esc(c.nome)}`;
}

function msgErro(e) {
  const m = (e && (e.message || e.error_description)) || String(e);
  if (/Invalid login credentials/i.test(m)) return 'E-mail ou senha incorretos.';
  if (/User already registered/i.test(m)) return 'Este e-mail já tem cadastro. Use "Entrar".';
  if (/Password should be at least/i.test(m)) return 'A senha precisa ter pelo menos 6 caracteres.';
  if (/Email not confirmed/i.test(m)) return 'Confirme seu e-mail pelo link que enviamos antes de entrar.';
  if (/email rate limit/i.test(m)) return 'Muitos cadastros seguidos. Espere alguns minutos e tente de novo, ou procure a recepção.';
  if (/rate limit|too many requests/i.test(m)) return 'Muitas tentativas seguidas. Espere um minuto e tente de novo.';
  if (/Email address .* is invalid|invalid email/i.test(m)) return 'E-mail inválido. Confira se digitou certo.';
  if (/Failed to fetch|NetworkError/i.test(m)) return 'Sem conexão. Tente de novo em instantes.';
  return m;
}

function aviso(el, texto, tipo = 'erro') {
  el.className = `aviso ${tipo}`;
  el.textContent = texto;
  el.hidden = !texto;
}

async function usuarioAtual() {
  const { data } = await sb.auth.getSession();
  return data.session?.user || null;
}

async function meuPerfil() {
  const u = await usuarioAtual();
  if (!u) return null;
  const { data } = await sb.from('escaladores').select('*').eq('id', u.id).maybeSingle();
  return data;
}

async function sair() {
  await sb.auth.signOut();
  location.href = 'index.html';
}

// Ordena o ranking pelos critérios do regulamento:
// pontos, TOPs na 1ª, TOPs, movimentos nos boulders sem TOP.
function ordenarRanking(linhas) {
  return linhas.sort((a, b) =>
    b.pontos - a.pontos || b.tops_1a - a.tops_1a || b.tops - a.tops || b.movimentos_sem_top - a.movimentos_sem_top);
}

function posicoes(linhas) {
  // empate perfeito em todos os critérios = mesma posição
  let pos = 0;
  return linhas.map((l, i) => {
    const p = linhas[i - 1];
    if (!p || p.pontos !== l.pontos || p.tops_1a !== l.tops_1a || p.tops !== l.tops || p.movimentos_sem_top !== l.movimentos_sem_top) pos = i + 1;
    return { ...l, pos };
  });
}

function baixarCSV(nome, linhas) {
  if (!linhas.length) return;
  const cols = Object.keys(linhas[0]);
  const csv = [cols.join(';')]
    .concat(linhas.map(l => cols.map(c => `"${String(l[c] ?? '').replace(/"/g, '""')}"`).join(';')))
    .join('\n');
  const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob(['﻿' + csv], { type: 'text/csv;charset=utf-8' }));
  a.download = nome;
  a.click();
}
