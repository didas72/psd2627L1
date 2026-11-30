# Alterações em `control_unit_gem.vhd`

## 1. Resumo Geral

O ficheiro [control_unit_gem.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/control_unit_gem.vhd) mantém exatamente a mesma entidade (`control_unit`) e as mesmas portas de [control_unit.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/control_unit.vhd), permitindo a substituição direta em [circuito.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/circuito.vhd) sem alterar nenhum dos restantes ficheiros do projeto.

Todas as correções baseiam-se nos problemas identificados em [erros_lab3.txt](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/erros_lab3.txt) para a unidade de controlo.

---

## 2. Alterações Efetuadas e Justificação Técnica

### 2.1. Estrutura da FSM e remoção do processo `process(next_state)`
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 31–50), existiam dois sinais (`current_state`, `next_state`) ligados por um processo combinacional `process (next_state)` que copiava `next_state <= ...` para `current_state`.
  - Em `control_unit_gem.vhd` (linhas 31–33 e 55–241), usa-se um único registo `state` atualizado dentro de `if rising_edge(clk)`, com cinco estados explícitos: `s_idle`, `s_pipelineFill`, `s_pipelineRun`, `s_pipelineFlush` e `s_done`.
- **Porquê**:
  - Elimina lógica combinacional desnecessária entre `next_state` e `current_state` e garante transições síncronas previsíveis.
  - O estado `s_idle` separa claramente o período antes de `start = '1'` do enchimento da pipeline (`s_pipelineFill`), e `s_done` mantém o circuito em repouso com `done = '1'` após concluir os 128 neurónios.

### 2.2. Reset completo de todos os registos e sinais (Erro 2.1)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 57–59), `if reset = '1' then` apenas atribuía `next_state <= s_pipelineFill;`, deixando `read_done` (`'U'`), contadores, endereços e sinais de controlo por inicializar.
  - Em `control_unit_gem.vhd` (linhas 58–80), `reset = '1'` reinicializa `state <= s_idle`, `fill_cnt`, `in_m`, `in_row`, `out_m`, `out_row`, `IM_address`, `WM0_address`, `WM1_address`, `hValid <= '0'`, `hAddress_old`, `done <= '0'`, `en_reg_la0_stN`, `en_reg_la0_acc`, `en_reg_h`, `en_reg_la1_stN`, `en_reg_o`, `reset_accum <= '1'`, `l0_done`, `last_h_la1_st0`, `last_h_la1_st1` e `last_h_o`.
  - Também são atribuídos concorrentemente `en_reg_i_buff <= '1'`, `en_reg_w0_buff <= '1'` e `en_reg_w1_buff <= '1'` (linhas 243–245), em vez de depender apenas do valor inicial na declaração da porta.
- **Porquê**:
  - Garante que após `rst = '1'` no testbench ([circuito_tb.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/circuito_tb.vhd), linhas 386–392) nenhum sinal fica indefinido (`'U'`) ou retém valores de uma execução anterior, permitindo também reiniciar o circuito com um novo `reset`.

### 2.3. Contagem exata da latência da pipeline na Layer 0 (Erro 1.B — Parte 1)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 63–90), `s_pipelineFill` esperava apenas até `layer0_counter = 6` e, devido ao atraso de `read_done` e ao valor inicial de `row = 0`, a linha `row = 0` do neurónio `0` entrava repetidamente na pipeline antes de `row` avançar.
  - Em `control_unit_gem.vhd`:
    - No estado `s_idle`, quando `start = '1'` (flanco `t0`, linhas 102–111), emite-se imediatamente `(in_m = 0, in_row = 0)`, avança-se `in_row <= to_unsigned(1, 3)`, limpa-se `fill_cnt <= (others => '0')`, ativa-se `en_reg_la0_stN <= (others => '1')` e passa-se a `s_pipelineFill`.
    - Em `s_pipelineFill` (linhas 114–141), `fill_cnt` conta de `0` a `9` (10 flancos adicionais, `t0 + 1` até `t0 + 10`) enquanto emite as linhas seguintes (`(0, 1)` até `(0, 7)`, `(1, 0)`, etc.). Quando `fill_cnt = 9` (flanco `t0 + 10`), ativa `en_reg_la0_acc <= '1'`, inicializa `out_m <= 0` e `out_row <= 0`, e transita para `s_pipelineRun`.
- **Porquê**:
  - Desde o registo de `IM_address`/`WM0_address` na `control_unit` (flanco `t0`) até o resultado de `(0, 0)` estar em `reg_la0_st8` passam exatamente **10 ciclos de relógio**:
    1. Registo de `IM_address`/`WM0_address` na `control_unit` (`+1`, flanco `t0`)
    2. Leitura síncrona de `IMem` e `WMem0` (`+1`, flanco `t0 + 1`)
    3. Registos `input_buff` e `weight0_buff` em `datapath.vhd` (`+1`, flanco `t0 + 2`)
    4. 8 estágios da árvore da Layer 0 (`reg_la0_st1` até `reg_la0_st8`, `+8`, flancos `t0 + 3` a `t0 + 10`)
  - No flanco `t0 + 11` (primeiro ciclo em `s_pipelineRun`), `reg_la0_st8` contém `(0, 0)` e `en_reg_la0_acc = '1'` acumula-o corretamente em `reg_la0_acc`.

### 2.4. Separação entre contadores de entrada e saída da pipeline (Erro 1.B — Parte 2)
- **O que mudou**:
  - Em `control_unit.vhd`, o mesmo par `(hAddress, row)` gerava os endereços na entrada (`IM_address`, `WM0_address`) e controlava `en_reg_h`, `hValid`, `reset_accum` e `hAddress_old` na saída.
  - Em `control_unit_gem.vhd` (linhas 35–38, 144–188), existem dois pares independentes:
    - **Entrada (emissão)**: `in_m` (`0..127`) e `in_row` (`0..7`).
    - **Saída (recolha)**: `out_m` (`0..127`) e `out_row` (`0..7`), que acompanham os dados 11 ciclos mais tarde à saída de `reg_la0_st8` / `reg_la0_acc`.
- **Porquê**:
  - Como a latência até ao acumulador é de 11 ciclos (que não é múltiplo de 8 nem de 7), partilhar os mesmos contadores fazia com que `en_reg_h` e `reset_accum` disparassem a meio da soma de neurónios diferentes, misturando somas parciais de um neurónio com o seguinte.

### 2.5. Correção do incremento de `row`, bolha em `row = 7` e compatibilidade com `reset_accum` (Erros 1.D e 1.E)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 111–122), `row <= row + 1;` estava fora do `if row = 7 then ... row <= "000"; end if;`, anulando `row <= "000";` em todos os ciclos. Além disso, em `row = 7`, `WM0_address` calculava `7 * hAddress + 7`, lendo a linha 0 do neurónio seguinte (ou a linha 896 fora da tabela usada).
  - Em `control_unit_gem.vhd`:
    - O incremento usa `if ... = 7 then ... <= (others => '0'); else ... <= ... + 1; end if;` tanto em `in_row` como em `out_row`.
    - Quando `in_row = 7`, atribui-se `WM0_address <= (others => '0')` (linhas 119–121 e 149–151), e `IMem` fornece a linha `row = 7` preenchida a zeros.
    - Em `out_row = 6` (linhas 172–177 e 201–205), após a acumulação da 7.ª linha (`row = 6`) do neurónio `out_m`, ativa-se `en_reg_h <= '1'`, `reset_accum <= '1'` e `en_reg_la0_acc <= '0'`.
- **Porquê**:
  - Em [datapath.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/datapath.vhd) (linhas 262–267 e 313–315), `if reset_accum = '1' then reg_la0_acc <= (others => '0');` aparece depois de `if en_reg_la0_acc = '1'`. Se `reset_accum = '1'` coincidisse com uma linha útil em `reg_la0_st8`, o valor dessa linha seria apagado.
  - Ao manter 8 ciclos por neurónio (usando a linha em branco `row = 7` da `IMem`), `reset_accum = '1'` atua exatamente durante o ciclo em que a bolha `row = 7` está em `reg_la0_st8`, limpando `reg_la0_acc` a zero sem perder nenhum pixel nem alterar `datapath.vhd`.

### 2.6. Atraso de 1 ciclo em `hValid` e `hAddress_out` face a `en_reg_h` (Erro 1.C)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 115–117), `en_reg_h <= '1'` e `hValid <= '1'` eram ativados no mesmo flanco.
  - Em `control_unit_gem.vhd` (linhas 172–187 e 201–218):
    - Em `out_row = 6`: ativa-se `en_reg_h <= '1'`.
    - Em `out_row = 7` (1 ciclo depois): ativa-se `hValid <= '1'` e `hAddress_old <= out_m`.
- **Porquê**:
  - Quando `en_reg_h = '1'` é visto num flanco de relógio, o `datapath` carrega `reg_h <= ReLU(reg_la0_acc)` nesse flanco, pelo que `hOut` só reflete o novo valor após esse flanco.
  - Ao atrasar `hValid` e `hAddress_old` 1 ciclo, o `check_proc` de [circuito_tb.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/circuito_tb.vhd) (linhas 407–424) vê `hValid = '1'` no flanco seguinte, quando `hOut` e `hAddr` já correspondem ao mesmo neurónio `out_m`.

### 2.7. Alinhamento de `WM1_address` com `reg_h` (Erro 2.3)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 67, 99 e 151), `WM1_address <= std_logic_vector(hAddress)` usava o índice da entrada da Layer 0.
  - Em `control_unit_gem.vhd` (linhas 168–171 e 198–200), `WM1_address <= std_logic_vector(out_m)` é atualizado em `out_row = 5`.
- **Porquê**:
  - Entre a atribuição de `WM1_address` (`out_row = 5`) e a entrada de `weight1_buff` no multiplicador da Layer 1 (`reg_la1_st1`) existem 2 ciclos de latência:
    1. Leitura síncrona de [WMem1.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/WMem1.vhd) (no flanco em que `out_row = 6` é processado).
    2. Registo `weight1_buff` em `datapath.vhd` (no flanco em que `out_row = 7` é processado, o mesmo flanco em que `reg_h` recebe `ReLU(reg_la0_acc)`).
  - Assim, no flanco seguinte, quando `en_reg_la1_stN(0) = '1'`, `reg_h` contém `h[out_m]` e `weight1_buff` contém exatamente os pesos `w1[0..9][out_m]`.

### 2.8. Correção de `<=` para `=` e controlo síncrono da Layer 1 (Erro 2.2)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 138 e 175), `if en_reg_la1_stN(1) <= '1' then` usava o operador relacional menor ou igual (`<=`), que é sempre verdadeiro para `'0'` e `'1'`, deixando `en_reg_o` permanentemente a `'1'`.
  - Em `control_unit_gem.vhd` (linhas 86–91), a propagação da Layer 1 é feita por deslocamento síncrono direto sem comparações incorretas:
    - `en_reg_la1_stN(0)` recebe `'1'` apenas em `out_row = 7` (quando `h[out_m]` fica disponível em `reg_h`).
    - `en_reg_la1_stN(1) <= en_reg_la1_stN(0);` ativa o acumulador `reg_la1_st2` 1 ciclo depois.
    - `en_reg_o <= last_h_la1_st1;` ativa `reg_o` apenas no ciclo em que o último neurónio (`out_m = 127`) termina de acumular em `reg_la1_st2`.
- **Porquê**:
  - Evita que `reg_o` capture resultados intermédios antes dos 128 neurónios da camada escondida serem acumulados na Layer 1.

### 2.9. Drenagem completa em `s_pipelineFlush` e sinal `done` (Erro 2.4)
- **O que mudou**:
  - Em `control_unit.vhd` (linhas 147–181), `s_pipelineFlush` deixava de incrementar `row` e nunca atribuía `done <= '1'`.
  - Em `control_unit_gem.vhd` (linhas 190–237):
    - Quando `in_m = 127` e `in_row = 7` em `s_pipelineRun`, transita para `s_pipelineFlush`.
    - Em `s_pipelineFlush`, enquanto `l0_done = '0'`, continua a avançar `(out_m, out_row)` até recolher o neurónio `out_m = 127, out_row = 7`, altura em que ativa `last_h_la1_st0 <= '1'` e `l0_done <= '1'`.
    - A propagação das flags `last_h_la1_st0 -> last_h_la1_st1 -> last_h_o` acompanha os últimos 2 estágios da Layer 1 até `en_reg_o = '1'`.
    - Quando `last_h_o = '1'` (no flanco em que `reg_o` carrega o resultado final da Layer 1), ativa `done <= '1'` e passa a `s_done`, mantendo `done <= '1'` até novo `reset = '1'`.
- **Porquê**:
  - Garante que todos os 128 neurónios escondidos são calculados, propagados pela Layer 1 até `reg_o` e que `wait until done = '1';` em `circuito_tb.vhd` (linha 399) termina no momento certo.

---

## 3. Resumo da Temporização (Neurónio `m = 0`)

| Flanco | Estado | Entrada (`in_m, in_row`) | Acontecimento na Pipeline / Saída |
| :--- | :--- | :--- | :--- |
| `t0` | `s_idle` (`start=1`) | Emite `(0, 0)` | Inicia `s_pipelineFill`, `en_reg_la0_stN <= "11111111"` |
| `t0 + 1`..`t0 + 9` | `s_pipelineFill` | Emite `(0, 1)`..`(1, 1)` | `(0, 0)` percorre `IMem`/`WMem0`, `buff` e `reg_la0_st1..7` |
| `t0 + 10` | `s_pipelineFill` | Emite `(1, 2)` | `reg_la0_st8` recebe `(0, 0)`; ativa `en_reg_la0_acc <= '1'` e vai para `s_pipelineRun` |
| `t0 + 11` | `s_pipelineRun` | Emite `(1, 3)` | `out_row = 0`: `reg_la0_acc` acumula `(0, 0)` |
| `t0 + 16` | `s_pipelineRun` | Emite `(2, 0)` | `out_row = 5`: `reg_la0_acc` acumula `(0, 5)`; `WM1_address <= 0` |
| `t0 + 17` | `s_pipelineRun` | Emite `(2, 1)` | `out_row = 6`: `reg_la0_acc` acumula `(0, 6)`; ativa `en_reg_h <= '1'`, `reset_accum <= '1'`, `en_reg_la0_acc <= '0'`; `WMem1` lê `m=0` |
| `t0 + 18` | `s_pipelineRun` | Emite `(2, 2)` | `out_row = 7`: `reg_h <= ReLU(acc)` (`h[0]`); `reg_la0_acc <= 0` (bolha `row=7`); `weight1_buff` lê `m=0`; ativa `hValid <= '1'`, `hAddress_old <= 0`, `en_reg_la1_stN(0) <= '1'` |
| `t0 + 19` | `s_pipelineRun` | Emite `(2, 3)` | Testbench lê `hOut = h[0]` com `hValid = '1'`; `reg_la1_st1` calcula `h[0]*w1[0]`; `en_reg_la1_stN(1) <= '1'` |
| `t0 + 20` | `s_pipelineRun` | Emite `(2, 4)` | `reg_la1_st2` acumula `reg_la1_st1` para `m = 0` |

---

## 4. Nota sobre Erros fora da `control_unit`

Os erros pertencentes ao [datapath.vhd](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/datapath.vhd) descritos em [erros_lab3.txt](file:///home/garcia/Desktop/faculdade/PSD/psd2627L1/lab3/erros_lab3.txt) — nomeadamente o tratamento dos pixels de entrada como *unsigned* (Erro 1.A) e o reset de `reg_o` / implementação de *argmax* (Erro 2.5) — não fazem parte de `control_unit_gem.vhd` por não terem sido pedidas alterações ao `datapath.vhd`.
