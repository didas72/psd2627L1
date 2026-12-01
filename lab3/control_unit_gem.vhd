library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity control_unit is
    port (
        IM_address_out      : out std_logic_vector(6 downto 0);
        WM0_address_out     : out std_logic_vector(9 downto 0);
        WM1_address_out     : out std_logic_vector(6 downto 0);
        img                 : in unsigned(3 downto 0); -- there are 16 images which can be selected through the switches
        hAddress_out        : out unsigned(6 downto 0) := (others => '0'); -- each m value indexes a hidden neuron
        hValid_out          : out std_logic;
        done                : out std_logic;
        reset               : in std_logic;
        start               : in std_logic;
        clk                 : in std_logic;
        en_reg_la0_stN_out  : out std_logic_vector(7 downto 0) := (others => '0'); -- enables of all stages of layer 0
        en_reg_la0_acc      : out std_logic;
        en_reg_h            : out std_logic;
        en_reg_la1_stN_out  : out std_logic_vector(1 downto 0);
        en_reg_o            : out std_logic;
        en_reg_i_buff       : out std_logic := '1';
        en_reg_w0_buff      : out std_logic := '1';
        en_reg_w1_buff      : out std_logic := '1';
        reset_accum         : out std_logic
    );
end control_unit;

architecture behavioral of control_unit is

    type fsm_state is (s_idle, s_pipelineFill, s_pipelineRun, s_pipelineFlush, s_getResult, s_done);

    signal state           : fsm_state := s_idle;
    signal fill_cnt        : unsigned(3 downto 0) := (others => '0');
    signal in_m            : unsigned(6 downto 0) := (others => '0');
    signal in_row          : unsigned(2 downto 0) := (others => '0');
    signal out_m           : unsigned(6 downto 0) := (others => '0');
    signal out_row         : unsigned(2 downto 0) := (others => '0');

    signal IM_address      : std_logic_vector(6 downto 0) := (others => '0');
    signal WM0_address     : std_logic_vector(9 downto 0) := (others => '0');
    signal WM1_address     : std_logic_vector(6 downto 0) := (others => '0');
    signal hValid          : std_logic := '0';
    signal hAddress_old    : unsigned(6 downto 0) := (others => '0');
    signal en_reg_la0_stN  : std_logic_vector(7 downto 0) := (others => '0');
    signal en_reg_la1_stN  : std_logic_vector(1 downto 0) := (others => '0');

    signal l0_done         : std_logic := '0';
    signal last_h_la1_st0  : std_logic := '0';
    signal last_h_la1_st1  : std_logic := '0';
    signal last_h_o        : std_logic := '0';
    signal result_cnt      : unsigned(1 downto 0) := (others => '0');
    signal start_released  : std_logic := '0';

begin

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                state           <= s_idle;
                fill_cnt        <= (others => '0');
                in_m            <= (others => '0');
                in_row          <= (others => '0');
                out_m           <= (others => '0');
                out_row         <= (others => '0');
                IM_address      <= (others => '0');
                WM0_address     <= (others => '0');
                WM1_address     <= (others => '0');
                hValid          <= '0';
                hAddress_old    <= (others => '0');
                done            <= '0';
                en_reg_la0_stN  <= (others => '0');
                en_reg_la0_acc  <= '0';
                en_reg_h        <= '0';
                en_reg_la1_stN  <= (others => '0');
                en_reg_o        <= '0';
                reset_accum     <= '1';
                l0_done         <= '0';
                last_h_la1_st0  <= '0';
                last_h_la1_st1  <= '0';
                last_h_o        <= '0';
                result_cnt      <= (others => '0');
                start_released  <= '0';
            else
                -- Defaults for single-cycle pulses and Layer 1 pipeline shift
                hValid            <= '0';
                en_reg_h          <= '0';
                reset_accum       <= '0';
                en_reg_la1_stN(0) <= '0';
                en_reg_la1_stN(1) <= en_reg_la1_stN(0);
                en_reg_o          <= last_h_la1_st1;
                last_h_la1_st0    <= '0';
                last_h_la1_st1    <= last_h_la1_st0;
                last_h_o          <= last_h_la1_st1;

                case state is

                    --* s_idle ----------------------------------------------------
                    when s_idle =>
                        done           <= '0';
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la0_acc <= '0';
                        l0_done        <= '0';

                        if start = '1' then
                            -- Issue (in_m = 0, in_row = 0) on the start edge
                            IM_address     <= std_logic_vector(resize(8 * img, 7));
                            WM0_address    <= (others => '0');
                            in_m           <= (others => '0');
                            in_row         <= to_unsigned(1, 3);
                            fill_cnt       <= (others => '0');
                            en_reg_la0_stN <= (others => '1');
                            state          <= s_pipelineFill;
                        end if;

                    --* s_pipelineFill --------------------------------------------
                    when s_pipelineFill =>
                        -- Issue next (in_m, in_row) into Layer 0 pipeline
                        IM_address     <= std_logic_vector(resize(8 * img + in_row, 7));
                        if in_row < 7 then
                            WM0_address <= std_logic_vector(resize(7 * in_m + in_row, 10));
                        else
                            WM0_address <= (others => '0');
                        end if;

                        if in_row = 7 then
                            in_row <= (others => '0');
                            in_m   <= in_m + 1;
                        else
                            in_row <= in_row + 1;
                        end if;

                        en_reg_la0_stN <= (others => '1');
                        en_reg_la0_acc <= '0';

                        if fill_cnt = 9 then
                            -- After 10 cycles, (0, 0) reaches reg_la0_st8; enable accumulator next cycle
                            en_reg_la0_acc <= '1';
                            out_m          <= (others => '0');
                            out_row        <= (others => '0');
                            state          <= s_pipelineRun;
                        else
                            fill_cnt <= fill_cnt + 1;
                        end if;

                    --* s_pipelineRun ---------------------------------------------
                    when s_pipelineRun =>
                        -- Input side: issue (in_m, in_row)
                        IM_address     <= std_logic_vector(resize(8 * img + in_row, 7));
                        if in_row < 7 then
                            WM0_address <= std_logic_vector(resize(7 * in_m + in_row, 10));
                        else
                            WM0_address <= (others => '0');
                        end if;

                        if in_row = 7 then
                            in_row <= (others => '0');
                            if in_m = 127 then
                                state <= s_pipelineFlush;
                            else
                                in_m <= in_m + 1;
                            end if;
                        else
                            in_row <= in_row + 1;
                        end if;

                        -- Output side: retire (out_m, out_row)
                        en_reg_la0_stN <= (others => '1');
                        en_reg_la0_acc <= '1';

                        if out_row = 5 then
                            -- Align WM1_address 2 cycles before reg_h is loaded (WMem1 + weight1_buff)
                            WM1_address <= std_logic_vector(out_m);
                            out_row     <= out_row + 1;
                        elsif out_row = 6 then
                            -- Capture reg_h <= ReLU(reg_la0_acc) and clear acc during row = 7 bubble
                            en_reg_h       <= '1';
                            reset_accum    <= '1';
                            en_reg_la0_acc <= '0';
                            out_row        <= out_row + 1;
                        elsif out_row = 7 then
                            -- hValid & hAddr delayed 1 cycle after en_reg_h so hOut is already updated
                            hValid            <= '1';
                            hAddress_old      <= out_m;
                            en_reg_la1_stN(0) <= '1';
                            out_row           <= (others => '0');
                            out_m             <= out_m + 1;
                        else
                            out_row <= out_row + 1;
                        end if;

                    --* s_pipelineFlush -------------------------------------------
                    when s_pipelineFlush =>
                        IM_address  <= (others => '0');
                        WM0_address <= (others => '0');

                        if l0_done = '0' then
                            en_reg_la0_stN <= (others => '1');
                            en_reg_la0_acc <= '1';

                            if out_row = 5 then
                                WM1_address <= std_logic_vector(out_m);
                                out_row     <= out_row + 1;
                            elsif out_row = 6 then
                                en_reg_h       <= '1';
                                reset_accum    <= '1';
                                en_reg_la0_acc <= '0';
                                out_row        <= out_row + 1;
                            elsif out_row = 7 then
                                hValid            <= '1';
                                hAddress_old      <= out_m;
                                en_reg_la1_stN(0) <= '1';
                                out_row           <= (others => '0');

                                if out_m = 127 then
                                    last_h_la1_st0 <= '1';
                                    l0_done        <= '1';
                                    en_reg_la0_acc <= '0';
                                else
                                    out_m <= out_m + 1;
                                end if;
                            else
                                out_row <= out_row + 1;
                            end if;
                        else
                            en_reg_la0_stN <= (others => '0');
                            en_reg_la0_acc <= '0';
                        end if;

                        if last_h_o = '1' then
                            result_cnt <= (others => '0');
                            state      <= s_getResult;
                        end if;

                    --* s_getResult -----------------------------------------------
                    when s_getResult =>
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la0_acc <= '0';

                        if result_cnt = 1 then
                            done           <= '1';
                            start_released <= '0';
                            state          <= s_done;
                        else
                            result_cnt <= result_cnt + 1;
                        end if;

                    --* s_done ----------------------------------------------------
                    when s_done =>
                        done           <= '1';
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la0_acc <= '0';
                        reset_accum    <= '1';

                        if start = '0' then
                            start_released <= '1';
                        elsif start_released = '1' and start = '1' then
                            done           <= '0';
                            l0_done        <= '0';
                            reset_accum    <= '0';
                            IM_address     <= std_logic_vector(resize(8 * img, 7));
                            WM0_address    <= (others => '0');
                            in_m           <= (others => '0');
                            in_row         <= to_unsigned(1, 3);
                            fill_cnt       <= (others => '0');
                            en_reg_la0_stN <= (others => '1');
                            state          <= s_pipelineFill;
                        end if;

                end case;
            end if;
        end if;
    end process;

    en_reg_i_buff      <= '1';
    en_reg_w0_buff     <= '1';
    en_reg_w1_buff     <= '1';
    IM_address_out     <= IM_address;
    WM0_address_out    <= WM0_address;
    WM1_address_out    <= WM1_address;
    hAddress_out       <= hAddress_old;
    hValid_out         <= hValid;
    en_reg_la0_stN_out <= en_reg_la0_stN;
    en_reg_la1_stN_out <= en_reg_la1_stN;

end behavioral;
