# Resumo Completo das Alterações (`control_unit_gem.vhd` e `datapath_gem.vhd`)

## Visão Geral

Foram criados dois novos ficheiros — [control_unit_gem.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/control_unit_gem.vhd) e [datapath_gem.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/datapath_gem.vhd) — mantendo exatamente as mesmas entidades (`control_unit` e `datapath`) e as mesmas portas de [control_unit.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/control_unit.vhd) e [datapath.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/datapath.vhd), para funcionarem como substitutos diretos em [circuito.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/circuito.vhd) sem modificar nenhum ficheiro original do projeto.

---

## Parte 1 — Alterações em `control_unit_gem.vhd`

### 1.1. FSM síncrona única (`s_idle`, `s_pipelineFill`, `s_pipelineRun`, `s_pipelineFlush`, `s_getResult`, `s_done`)
- **O que mudou**: Em `control_unit.vhd` (linhas 31–50), existiam `current_state`, `next_state` e um processo combinacional `process (next_state)`. Em `control_unit_gem.vhd` (linhas 31–33 e 55–274), passou a existir um único registo `state` dentro de `if rising_edge(clk)` com 6 estados explícitos.
- **Porquê**: Elimina lógica combinacional redundante e garante transições síncronas limpas desde o repouso inicial (`s_idle`) até à conclusão do *argmax* (`s_getResult` -> `s_done`).

### 1.2. Reset completo de todos os registos e sinais (Erro 2.1 de `erros_lab3.txt`)
- **O que mudou**: Em `control_unit.vhd` (linhas 57–59), `reset = '1'` apenas fazia `next_state <= s_pipelineFill;`, deixando `read_done` (`'U'`), contadores, endereços e enables por inicializar. Em `control_unit_gem.vhd` (linhas 58–82), `reset = '1'` inicializa todos os registos (`state <= s_idle`, `fill_cnt`, `in_m`, `in_row`, `out_m`, `out_row`, `IM_address`, `WM0_address`, `WM1_address`, `hValid`, `hAddress_old`, `done`, `en_reg_la0_stN`, `en_reg_la0_acc`, `en_reg_h`, `en_reg_la1_stN`, `en_reg_o`, `reset_accum <= '1'`, `l0_done`, `last_h_la1_st0`, `last_h_la1_st1`, `last_h_o`, `result_cnt`, `start_released`). Além disso, `en_reg_i_buff`, `en_reg_w0_buff` e `en_reg_w1_buff` são conduzidos concorrentemente a `'1'` (linhas 276–278).
- **Porquê**: Evita valores `'U'` após o reset e garante um estado inicial determinístico.

### 1.3. Latência exata da pipeline na Layer 0 (Erro 1.B — Parte 1)
- **O que mudou**: Em `control_unit.vhd` (linhas 63–90), `s_pipelineFill` esperava apenas até `layer0_counter = 6` e a linha `row = 0` do neurónio `0` entrava repetidamente na pipeline no arranque. Em `control_unit_gem.vhd`:
  - Em `s_idle` com `start = '1'` (flanco `t0`, linhas 104–113), emite `(in_m = 0, in_row = 0)`, avança `in_row <= to_unsigned(1, 3)`, zera `fill_cnt`, ativa `en_reg_la0_stN <= (others => '1')` e vai para `s_pipelineFill`.
  - Em `s_pipelineFill` (linhas 116–143), `fill_cnt` conta de `0` a `9` (flancos `t0 + 1`..`t0 + 10`) enquanto emite as linhas seguintes. Quando `fill_cnt = 9` (flanco `t0 + 10`), ativa `en_reg_la0_acc <= '1'`, inicializa `out_m <= 0`, `out_row <= 0` e transita para `s_pipelineRun`.
- **Porquê**: Existem **10 ciclos** entre o registo de `IM_address`/`WM0_address` e a chegada do resultado a `reg_la0_st8` (`+1` endereço registado, `+1` leitura síncrona BRAM, `+1` `input_buff`/`weight0_buff`, `+8` estágios `reg_la0_st1..8`, totalizando 11 ciclos até acumular em `reg_la0_acc`).

### 1.4. Separação entre contadores de entrada e saída (Erro 1.B — Parte 2)
- **O que mudou**: Em vez de usar um único par `(hAddress, row)`, `control_unit_gem.vhd` usa `(in_m, in_row)` para emitir endereços na entrada e `(out_m, out_row)` para recolher os resultados na saída da Layer 0 (linhas 35–38 e 146–190).
- **Porquê**: Como 11 ciclos não é múltiplo de 8 nem de 7, usar os mesmos contadores na entrada e saída misturava linhas de neurónios diferentes no acumulador.

### 1.5. Incremento de `row`, bolha em `row = 7` e compatibilidade com `reset_accum` (Erros 1.D e 1.E)
- **O que mudou**:
  - Corrigido o incremento com `if ... = 7 then ... <= (others => '0'); else ... <= ... + 1; end if;` (eliminando o `row <= row + 1;` fora do `if` que anulava `row <= "000";`).
  - Quando `in_row = 7`, `WM0_address <= (others => '0')` (linhas 119–123 e 149–153), evitando ler a linha 0 do neurónio seguinte ou endereços fora da zona útil.
  - Em `out_row = 6` (linhas 174–179 e 203–207), ativa-se `en_reg_h <= '1'`, `reset_accum <= '1'` e `en_reg_la0_acc <= '0'`.
- **Porquê**: Em `datapath.vhd` (e `datapath_gem.vhd`), `if reset_accum = '1' then reg_la0_acc <= (others => '0');` aparece depois de `if en_reg_la0_acc = '1'`. Manter 8 ciclos por neurónio faz com que `reset_accum = '1'` limpe `reg_la0_acc` durante o ciclo da linha em branco `row = 7` da `IMem`, sem descartar dados reais.

### 1.6. Atraso de 1 ciclo de `hValid` e `hAddress_out` após `en_reg_h` (Erro 1.C)
- **O que mudou**: `en_reg_h <= '1'` é ativado em `out_row = 6`, enquanto `hValid <= '1'` e `hAddress_old <= out_m` são ativados em `out_row = 7` (linhas 180–186 e 208–215).
- **Porquê**: `reg_h` (`hOut`) só fica atualizado após o flanco em que `en_reg_h = '1'`. Atrasar `hValid` e `hAddress_out` 1 ciclo alinha-os exatamente com o novo `hOut` quando o testbench ([circuito_tb.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/circuito_tb.vhd), linhas 407–424) amostra `hValid = '1'`.

### 1.7. Alinhamento de `WM1_address` com `reg_h` (Erro 2.3)
- **O que mudou**: `WM1_address <= std_logic_vector(out_m)` é atualizado em `out_row = 5` (linhas 170–173 e 200–202).
- **Porquê**: Compensa os 2 ciclos de latência até o multiplicador da Layer 1 (`+1` leitura síncrona em [WMem1.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/WMem1.vhd), `+1` registo `weight1_buff` em `datapath_gem.vhd`), garantindo que `weight1_buff` tem `w1[0..9][out_m]` no mesmo flanco em que `reg_h` tem `h[out_m]`.

### 1.8. Correção de `<=` para `=` e controlo da Layer 1 (Erro 2.2)
- **O que mudou**: Removida a comparação inválida `if en_reg_la1_stN(1) <= '1'` (que mantinha `en_reg_o` sempre a `'1'`). O controlo da Layer 1 faz deslocamento síncrono explícito (linhas 88–93): `en_reg_la1_stN(0)` ativa em `out_row = 7`, `en_reg_la1_stN(1) <= en_reg_la1_stN(0)`, e `en_reg_o <= last_h_la1_st1`.
- **Porquê**: Garante que `reg_o` só captura `reg_la1_st2` depois de acumulados todos os 128 neurónios escondidos.

### 1.9. Drenagem em `s_pipelineFlush`, estado `s_getResult` e re-arranque em `s_done` (Erro 2.4 + Argmax)
- **O que mudou**:
  - `s_pipelineFlush` (linhas 192–234) continua a drenar os restantes neurónios da Layer 0 até `out_m = 127, out_row = 7` (`l0_done <= '1'`, `last_h_la1_st0 <= '1'`) e acompanha o último dado pela Layer 1 até `last_h_o = '1'`.
  - Quando `last_h_o = '1'`, transita para `s_getResult` (linhas 237–247), onde aguarda 2 ciclos (`result_cnt = 0` e `1`) para completar os 2 estágios do *argmax* em `datapath_gem.vhd` antes de ativar `done <= '1'` e passar a `s_done`.
  - Em `s_done` (linhas 250–269), `start_released` deteta quando `start` regressa a `'0'`, permitindo iniciar uma nova classificação com um novo pulso de `start = '1'` sem precisar de `reset = '1'`.
- **Porquê**: Garante que `result` já está estável quando `done` sobe a `'1'` e permite classificar várias imagens seguidas na FPGA apenas mudando os switches `img` e premindo `start`.

---

## Parte 2 — Alterações em `datapath_gem.vhd`

### 2.1. Layer 0 preservada sem alterações
- **O que mudou**: Nada na Layer 0 foi alterado. `input_buff`, `weight0_buff`, `reg_la0_st1..8`, `reg_la0_acc`, `reg_h`, `h_out <= reg_h` e `reset_accum` são idênticos aos de `datapath.vhd`.
- **Porquê**: Pedido explícito de não mexer na Layer 0 (já validada).

### 2.2. Reset de `reg_o` e dos registos do *argmax* (Erro 2.5)
- **O que mudou**: No ramo `if rst = '1'` (linhas 156–164), adicionados loops/atribuições de reset para `reg_o(0..9)`, `arg_val_s1(0..2)`, `arg_idx_s1(0..2)` e `reg_result`.
- **Porquê**: Evita valores indeterminados na saída `result` após o reset.

### 2.3. Limpeza de `reg_la1_st2` entre imagens
- **O que mudou**: Dentro de `if en_reg_o = '1'` (linhas 320–326), além de `reg_o(i) <= reg_la1_st2(i);`, faz-se `reg_la1_st2(i) <= (others => '0');`.
- **Porquê**: Em VHDL, as leituras de sinais no processo usam o valor anterior ao flanco, pelo que `reg_o` recebe o valor final acumulado enquanto `reg_la1_st2` fica zerado para a próxima imagem (mesmo sem `rst = '1'`).

### 2.4. Implementação do *argmax* em pipeline de 2 estágios (`result <= reg_result`) (Erro 2.5)
- **O que mudou**: Adicionados os sinais `arg_val_s1`, `arg_idx_s1` e `reg_result` (linhas 62–63 e 88–90), a saída concorrente `result <= reg_result;` (linha 103) e a árvore de comparação de 2 estágios sobre `reg_o(0..9)` (linhas 328–386):
  - **Estágio 1**: compara os pares `(0,1)`, `(2,3)`, `(4,5)`, `(6,7)`, `(8,9)` em `signed(31 downto 0)` e reduz para 3 vencedores em `arg_val_s1(0..2)` / `arg_idx_s1(0..2)`.
  - **Estágio 2**: compara os 3 vencedores e grava o índice final (`0..9`) em `reg_result`.
- **Porquê**: Implementa `result = argmax(o[0..9])` exigido pelo enunciado. Todas as comparações usam `>` estrito com o índice menor no ramo `else`, garantindo que em caso de empate vence sempre o **primeiro máximo** (menor índice), em concordância com [mlp_model.py](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/SW-model-2026116/mlp_model.py#L156-L158).

### 2.5. Lista de sensibilidade e limpeza do código
- **O que mudou**: Lista de sensibilidade reduzida a `process (clk)` (linha 105) e removido o bloco antigo comentado no final de `datapath.vhd`.
- **Porquê**: O reset é síncrono (dentro de `if rising_edge(clk)`), evitando *warnings* de síntese/simulação.

---

## Parte 3 — Temporização Completa (Início e Fim)

| Flanco | Estado (`control_unit_gem`) | Layer 0 / Layer 1 / Argmax (`datapath_gem`) |
| :--- | :--- | :--- |
| `t0` | `s_idle` (`start=1`) -> `s_pipelineFill` | Emite `(in_m=0, in_row=0)`, ativa `en_reg_la0_stN` |
| `t0 + 1`..`t0 + 10` | `s_pipelineFill` (`fill_cnt = 0..9`) | `(0, 0)` percorre `IMem`/`WMem0`, `buff` e `reg_la0_st1..8`; no flanco `t0 + 10`, ativa `en_reg_la0_acc <= '1'` |
| `t0 + 11` | `s_pipelineRun` (`out_m=0, out_row=0`) | `reg_la0_acc` acumula `(0, 0)` |
| `t0 + 16` | `s_pipelineRun` (`out_m=0, out_row=5`) | `reg_la0_acc` acumula `(0, 5)`; `WM1_address <= 0` |
| `t0 + 17` | `s_pipelineRun` (`out_m=0, out_row=6`) | `reg_la0_acc` acumula `(0, 6)`; ativa `en_reg_h <= '1'`, `reset_accum <= '1'`, `en_reg_la0_acc <= '0'`; `WMem1` lê `m=0` |
| `t0 + 18` | `s_pipelineRun` (`out_m=0, out_row=7`) | `reg_h <= h[0]`, `reg_la0_acc <= 0` (bolha `row=7`), `weight1_buff <= w1[0..9][0]`; ativa `hValid <= '1'`, `hAddress_old <= 0`, `en_reg_la1_stN(0) <= '1'` |
| `t0 + 19` | `s_pipelineRun` | `hValid = '1'` com `hOut = h[0]`; `reg_la1_st1` calcula `h[0]*w1[0..9][0] >> 5`; ativa `en_reg_la1_stN(1) <= '1'` |
| `t0 + 20` | `s_pipelineRun` | `reg_la1_st2` acumula a contribuição de `m=0` |
| ... | ... | Repete-se para `m = 1..127` |
| `Tf` (`last_h_o = 1`) | `s_pipelineFlush` -> `s_getResult` | `en_reg_o = '1'`: `reg_o <= reg_la1_st2` (`o[0..9]` finais) e `reg_la1_st2 <= 0` |
| `Tf + 1` | `s_getResult` (`result_cnt = 0`) | Argmax Estágio 1 -> `arg_val_s1`, `arg_idx_s1` |
| `Tf + 2` | `s_getResult` (`result_cnt = 1`) -> `s_done` | Argmax Estágio 2 -> `reg_result` (`result` válido); `done <= '1'` |

---

## Como usar no Vivado

Para simular ou sintetizar com estas correções sem alterar os ficheiros originais, basta substituir na lista de *sources* do projeto Vivado:
- `control_unit.vhd` por [control_unit_gem.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/control_unit_gem.vhd)
- `datapath.vhd` por [datapath_gem.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/datapath_gem.vhd)
