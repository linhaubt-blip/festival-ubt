# Festival UBT Escalada · app de pontuação

Site simples para celular em que cada escalador faz login e lança a própria pontuação, sem fiscal.
Regras: [Regulamento Ranking UBT](https://docs.google.com/document/d/1ok9tLy5IM1x38QOl20yNqzv0VMb9EUoTHolVldbxdFY/edit).

## Páginas

| Página | Quem usa | O que faz |
| --- | --- | --- |
| `index.html` | Escaladores | Criar conta, entrar, trocar senha, preencher cadastro |
| `app.html` | Escaladores | Lançar boulder pelo código, ver e corrigir as próprias pontuações, equipe |
| `ranking.html` | Todos (sem login) | Ranking por unidade e categoria, e de equipes. `?tv=1` deixa a fonte grande para TV |
| `admin.html` | Recepção e gerência | Etapas, boulders e códigos, correções, conferência, exportar CSV |

## Estrutura

```
supabase/schema.sql   banco de dados, regras de pontuação e segurança (rodar uma vez)
site/                 arquivos do site (HTML, CSS e JS puros, sem compilação)
site/config.js        endereço e chave pública do Supabase
```

## Como publicar (uma vez)

### 1. Supabase (banco de dados e login)

1. Em [supabase.com](https://supabase.com), crie um projeto (região **South America (São Paulo)**). Guarde a senha do banco.
2. Abra **SQL Editor**, cole todo o conteúdo de `supabase/schema.sql` e clique em **Run**. (Projetos que rodaram a versão antiga do arquivo: rode também `supabase/002_permissoes.sql`.)
3. Em **Authentication > Sign In / Providers > Email**, desligue **Confirm email**.
   O servidor de e-mail grátis do Supabase envia só 2 e-mails por hora; com a confirmação ligada, quase ninguém conseguiria se cadastrar.
4. Em **Authentication > Rate Limits**, aumente **Sign-ups and sign-ins** para **300 a cada 5 minutos**.
   O padrão (30 a cada 5 minutos por endereço IP) bloquearia o festival, porque todo mundo no Wi‑Fi da academia usa o mesmo IP.
5. (Recomendado) Em **Authentication > SMTP Settings**, configure um envio de e-mail próprio (por exemplo, Brevo ou Resend, ambos com plano grátis) para o "esqueci minha senha" funcionar com volume.
6. Em **Authentication > URL Configuration**, coloque o endereço do site (passo 2) em **Site URL** e em **Redirect URLs**.
7. Em **Project Settings > API**, copie **Project URL** e a chave **anon public** para `site/config.js`.

### 2. Hospedagem do site (Netlify, grátis)

1. Em [netlify.com](https://www.netlify.com), entre com o GitHub e escolha **Add new site > Import from Git** > repositório `festival-ubt`.
2. Deixe **Base directory** vazio e **Publish directory** = `site` (o arquivo `netlify.toml` já diz isso).
3. A cada alteração no GitHub, o Netlify publica sozinho.

O GitHub Pages grátis só funciona com repositório público; por isso o Netlify.

### 3. Dar acesso à organização

A pessoa cria uma conta normal no site (`index.html`, só o passo de e-mail e senha). Depois, no **SQL Editor** do Supabase:

```sql
-- Recepção de Brasília
insert into administradores (user_id, unidade_id, papel)
select id, 'B', 'recepcao' from auth.users where email = 'recepcao.bsb@exemplo.com';

-- Gerência (vê as duas unidades)
insert into administradores (user_id, unidade_id, papel)
select id, null, 'gerencia' from auth.users where email = 'gerencia@exemplo.com';
```

Unidades cadastradas: `B` = UBT Brasília, `C` = UBT Curitiba.

## Antes de cada festival

1. Em `admin.html > Etapas`, crie as etapas com início e fim. Fora desse horário, ninguém lança naquela etapa.
   Cada boulder pertence a uma etapa (escolhida na aba Boulders).
   Depois do fim, o escalador tem **15 minutos** para corrigir; depois, só a organização altera.
2. Em `admin.html > Boulders`, cadastre os boulders. O código (ex.: `B-472`) é gerado sozinho.
   Fit e Módulo no chão: use "Liberado a partir de" com o horário da bateria da tarde de sábado.
3. Clique em **Imprimir adesivos** e cole cada código ao lado do boulder.
4. Peça aos escaladores para criarem a conta **antes** do dia (menos fila no Wi‑Fi).

## Regras de pontuação aplicadas

- TOP na 1ª tentativa: pontos do TOP + 10%.
- TOP na 2ª tentativa: pontos do TOP − 1.
- Sem TOP: agarras alcançadas × (pontos do TOP ÷ movimentos do boulder).
- Desempate na etapa: TOPs na 1ª, depois total de TOPs, depois movimentos nos boulders sem TOP.
- A colocação em cada etapa, por categoria, vale pontos de ranking (1º = 40, 2º = 37 … 20º = 1; tabela `pontos_colocacao`).
  O Ranking Geral soma esses pontos; empate é desfeito pela soma das pontuações das etapas.
- O ranking mostra 2 casas decimais; o banco guarda o valor completo.
- Boulders Kids só podem ser lançados por Semente e Broto e não contam no ranking adulto.
  No ranking Kids contam todos os boulders da criança.
- Equipes (até 5 pessoas da mesma unidade): em cada etapa, soma da pontuação adulta de cada integrante com o handicap do regulamento; o geral soma as etapas.
- Se a organização mudar os pontos ou movimentos de um boulder, os lançamentos dele são recalculados.

## Segurança

- Cada escalador só lê e altera os próprios lançamentos; a gravação passa por funções que conferem unidade, horário da etapa e limites.
- A lista de boulders e códigos não é pública.
- O ranking público mostra só nome e pontos.
- Toda alteração de lançamento fica no histórico, com quem fez e quando; a aba **Conferência** lista casos fora do padrão.

## Inscrição por etapa (007_inscricoes.sql)
- Cada etapa tem "Exige inscrição" (padrão: sim) e "Vagas" (vazio = sem limite), editáveis no Admin > Etapas.
- O escalador se inscreve na aba **Etapas** do app. Só inscritos lançam boulders quando a etapa exige inscrição.
- Pode cancelar até lançar o primeiro boulder na etapa. Admin vê, exporta (CSV) e remove inscritos.

## Edição de cadastro (008_editar_cadastro.sql)
- Escalador: aba **Equipe e cadastro** no app edita nome, nascimento, código do ranking semanal, e-mail e senha. Unidade, categoria, ranking adulto e sexo podem ser mudados até o primeiro lançamento; depois, só pela recepção.
- Admin > Escaladores > Abrir: edita todos os campos e mostra o e-mail de login.
- A equipe só muda pelo código (o escalador não altera equipe_id diretamente).

## Ranking público e TV
- Ranking sem login: https://festival-ubt.netlify.app/ranking (botão também na tela de login).
- Apresentação para TV: https://festival-ubt.netlify.app/tv. Escolha a unidade e clique em Começar: mostra uma categoria por vez, rola devagar até o fim e passa para a próxima, em loop. O endereço fica salvo com as opções; recarregar a página recomeça sozinho.

## Estatísticas dos boulders (009_estatisticas_boulders.sql)
- Ranking > aba **Boulders**: TOPs, TOP na 1ª, TOP na 2ª e sem TOP de cada boulder (da etapa escolhida, ou de todas em "Ranking geral"). Público.
- Tocar no código mostra quem lançou (só para quem está logado).

## Ranking por sexo (010_ranking_por_sexo.sql)
- Comecei ontem, Já sou da galera e Sapatilha de ouro têm ranking Masculino e Feminino separados (posição, pontos de colocação e geral). Semente e Broto seguem únicos.
- As views ranking_etapa e ranking_geral ganharam a coluna `divisao` ('M', 'F' ou 'U'). O site filtra por categoria + divisão (RANKINGS em common.js).
- Equipes não mudam: continuam somando todos os integrantes com o handicap.

## X melhores boulders (011_melhores_boulders.sql)
- Admin > Etapas > "Boulders que contam": vazio = valem todos; um número X = só os X boulders de maior pontuação de cada escalador entram no total e nos desempates daquela etapa.
- No app, os boulders fora dos X melhores aparecem riscados em "Minhas pontuações".
