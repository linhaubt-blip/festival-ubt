# Teste de carga · 15/12/2026

Simulação de 350 escaladores no mesmo endereço IP (como no Wi‑Fi da academia), rodada pelo navegador
contra o projeto Supabase gratuito real, numa unidade fictícia "T" com 30 boulders.

## Pico de uso (5,7 minutos)

Cada escalador lançava um boulder a cada 10 a 40 segundos e consultava o ranking a cada 30 segundos.
Isso dá 726 lançamentos por minuto, cerca de 25 vezes o ritmo esperado no festival
(350 pessoas × 15 boulders em 3 horas ≈ 30 por minuto).

| Operação | Quantidade | Mediana | 95% abaixo de | Máximo | Erros |
| --- | ---: | ---: | ---: | ---: | ---: |
| Buscar boulder | 4.113 | 78 ms | 145 ms | 2,2 s | 0 |
| Lançar | 4.113 | 73 ms | 131 ms | 2,2 s | 0 |
| Ranking | 2.253 | 96 ms | 289 ms | 2,5 s | 0 |
| Minhas pontuações | 659 | 243 ms | 711 ms | 1,8 s | 0 |

## Cadastro

| Operação | Quantidade | Mediana | 95% abaixo de | Erros |
| --- | ---: | ---: | ---: | ---: |
| Criar conta | 350 | 233 ms | 770 ms | 228 bloqueios temporários |
| Preencher cadastro | 350 | 81 ms | 229 ms | 0 |

Os 350 cadastros levaram 5,6 minutos porque o Supabase limita criações de conta e logins por endereço IP.
Todos entraram depois de esperar; ninguém ficou de fora.

## Conclusões

- Lançar pontuação e ver ranking aguentam o festival com folga no plano gratuito.
- O gargalo é criar conta ou entrar no mesmo Wi‑Fi ao mesmo tempo. Para o dia do festival:
  pedir que todos criem a conta antes, em casa, e conferir o limite em Authentication > Rate Limits.
