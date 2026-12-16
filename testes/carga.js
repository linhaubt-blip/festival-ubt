/*
 * Teste de carga do Festival UBT.
 * Roda dentro de uma página do site (onde supabase-js e config.js já estão carregados).
 * Simula N escaladores no mesmo endereço IP (como no Wi-Fi da academia):
 *   1. cada um cria conta e preenche o cadastro na unidade "T";
 *   2. durante DURACAO_MIN minutos, cada um lança um boulder a cada 10-40 s
 *      (buscar + lançar, às vezes corrigindo) e consulta o ranking a cada 30 s.
 * Uso: window.CARGA = { N: 350, DURACAO_MIN: 5, CONCORRENCIA_CADASTRO: 15, CODIGOS: [...] };
 *      depois cole este arquivo; o andamento fica em window.RESULTADO.
 */
(async () => {
  const { N, DURACAO_MIN, CONCORRENCIA_CADASTRO, CODIGOS } = window.CARGA;
  const R = window.RESULTADO = { fase: 'cadastro', inicio: Date.now(), ops: {}, erros: {}, usuarios: 0 };
  const cats = ['comecei_ontem', 'ja_sou_da_galera', 'sapatilha_de_ouro'];
  const espera = ms => new Promise(r => setTimeout(r, ms));
  const sorteio = a => a[Math.floor(Math.random() * a.length)];

  async function medir(nome, fn) {
    const t = performance.now();
    let res;
    try { res = await fn(); } catch (e) { res = { error: e }; }
    const ms = performance.now() - t;
    (R.ops[nome] ||= []).push(ms);
    if (res && res.error) {
      const m = (res.error.message || String(res.error)).slice(0, 80);
      R.erros[nome + ': ' + m] = (R.erros[nome + ': ' + m] || 0) + 1;
    }
    return res;
  }

  // 1. Cadastro
  const clientes = [];
  let proximo = 1;
  async function cadastrar() {
    while (proximo <= N) {
      const i = proximo++;
      const c = window.supabase.createClient(CFG.SUPABASE_URL, CFG.SUPABASE_ANON_KEY, {
        auth: { persistSession: false, autoRefreshToken: true, storageKey: 'carga-' + i },
      });
      const email = `carga.${String(i).padStart(3, '0')}@ubtescalada.com.br`;
      const senha = 'Carga-' + Math.random().toString(36).slice(2, 12);
      let s;
      for (let tentativa = 0; tentativa < 30; tentativa++) {
        s = await medir('cadastro (auth)', () => c.auth.signUp({ email, password: senha }));
        if (!s.error || !/rate limit|too many/i.test(s.error.message)) break;
        R.bloqueiosCadastro = (R.bloqueiosCadastro || 0) + 1;
        await espera(20000);
      }
      if (s.error || !s.data?.session) continue;
      const p = await medir('cadastro (perfil)', () => c.from('escaladores').insert({
        id: s.data.user.id, nome: `Carga ${i}`, unidade_id: 'T', categoria: sorteio(cats),
        sexo: sorteio(['F', 'M']), nascimento: '1995-01-01',
      }));
      if (!p.error) { clientes.push(c); R.usuarios = clientes.length; }
    }
  }
  await Promise.all(Array.from({ length: CONCORRENCIA_CADASTRO }, cadastrar));

  // 2. Pico de uso
  R.fase = 'pico'; R.inicioPico = Date.now();
  const fim = Date.now() + DURACAO_MIN * 60000;
  async function escalador(c) {
    await espera(Math.random() * 20000);
    let proxRanking = Date.now() + Math.random() * 30000;
    while (Date.now() < fim) {
      const cod = sorteio(CODIGOS);
      const b = await medir('buscar boulder', () => c.rpc('buscar_boulder', { p_codigo: cod }));
      const movs = b.data?.[0]?.movimentos || 10;
      const r = Math.random();
      const args = r < 0.3 ? { p_resultado: 'top1' } : r < 0.5 ? { p_resultado: 'top2' }
        : { p_resultado: 'parcial', p_agarras: Math.floor(Math.random() * movs) };
      await medir('lançar', () => c.rpc('lancar', { p_codigo: cod, ...args }));
      if (Date.now() > proxRanking) {
        await medir('ranking', () => c.from('ranking_individual')
          .select('id, nome, pontos, tops_1a, tops, movimentos_sem_top').eq('unidade_id', 'T').eq('ranking', sorteio(cats)));
        if (Math.random() < 0.3) await medir('minhas pontuações', () => c.from('lancamentos').select('id, pontos, boulders(codigo)'));
        proxRanking = Date.now() + 30000;
      }
      await espera(10000 + Math.random() * 30000);
    }
  }
  await Promise.all(clientes.map(escalador));
  R.fase = 'fim'; R.fim = Date.now();
})();

window.resumoCarga = () => {
  const R = window.RESULTADO;
  const pct = (a, p) => { const s = [...a].sort((x, y) => x - y); return Math.round(s[Math.min(s.length - 1, Math.floor(p * s.length))]); };
  const ops = Object.fromEntries(Object.entries(R.ops).map(([k, v]) => [k, { n: v.length, mediana_ms: pct(v, 0.5), p95_ms: pct(v, 0.95), max_ms: Math.round(Math.max(...v)) }]));
  return { fase: R.fase, usuarios: R.usuarios, minutos: ((Date.now() - R.inicio) / 60000).toFixed(1), ops, erros: R.erros };
};
