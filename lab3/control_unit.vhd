library IEEE;
use IEEE.STD_LOGIC_1164.all;
use IEEE.NUMERIC_STD.all;

entity control_unit is
    port (
        IM_address_out      : out std_logic_vector(6 downto 0);
        WM0_address_out     : out std_logic_vector(9 downto 0);
        WM1_address_out     : out std_logic_vector(6 downto 0);
        img                 : in unsigned(3 downto 0); -- there are 16 images which can be selected through the switches
        hAddress_buf        : out unsigned(6 downto 0); -- each m value indexes a hidden neuron
        hValid_out          : out std_logic;
        done                : out std_logic;
        reset               : in std_logic;
        start               : in std_logic;
        clk                 : in std_logic; 
        en_reg_la0_stN_out  : out std_logic_vector(7 downto 0); -- enables of all stages of layer 0
        en_reg_la0_acc      : out std_logic; -- enable layer 0 accumulator
        en_reg_h            : out std_logic; -- enable reg to store accumulator value
        en_reg_la1_stN_out  : out std_logic_vector(1 downto 0);
        en_reg_o            : out std_logic;
        en_reg_mem          : out std_logic;
        reset_accum         : out std_logic
    );
end control_unit;

architecture behavioral of control_unit is

    type fsm_state is (s_init, s_pipelineFill, s_pipelineRun, s_pipelineFlush, s_getResult, s_done);

    signal current_state    : fsm_state;
    signal next_state       : fsm_state;

    signal layer0_counter   : unsigned(3 downto 0); -- count up to 10. Setting addr + Reading mem + 1 multiplier stage + 7 stages of adders
    
    signal in_hAddress, out_hAddress, hAddress_old : unsigned(6 downto 0); -- 128 neurons => 7 bits needed
    signal in_row, out_row                         : unsigned(2 downto 0); -- each image has 7 rows (784 pixels / 112) + 1 empty row
    signal hValid                                  : std_logic := '0';

    signal IM_address   : std_logic_vector(6 downto 0);
    signal WM0_address  : std_logic_vector(9 downto 0);
    signal WM1_address  : std_logic_vector(6 downto 0);
    
    signal en_reg_la0_stN  : std_logic_vector(7 downto 0); -- enables of all stages of layer 0
    signal en_reg_la1_stN  : std_logic_vector(1 downto 0); -- enables of all stages of layer 1

    signal l0_done         : std_logic;
    signal last_h_la1_st0  : std_logic;
    signal last_h_la1_st1  : std_logic;
    signal en_reg_o_aux    : std_logic; 
    signal result_counter  : unsigned(1 downto 0); -- counter to make sure datapath has time to calculate result before setting "done"
    
    signal start_released : std_logic; -- check if the button has been released to avoid repeating the operation multiple times in a press

begin

    process (next_state)
    begin
        current_state <= next_state;
    end process;


    process (clk)
    begin
        if rising_edge(clk) then

            if reset = '1' then
                next_state      <= s_init;
                layer0_counter  <= (others => '0');
                in_hAddress     <= (others => '0');
                in_row          <= (others => '0');
                out_hAddress    <= (others => '0');
                hAddress_old    <= (others => '0');
                out_row         <= (others => '0');
                IM_address      <= (others => '0');
                WM0_address     <= (others => '0');
                WM1_address     <= (others => '0');
                hValid          <= '0';
                done            <= '0';
                en_reg_la0_stN  <= (others => '0');
                en_reg_la0_acc  <= '0';
                en_reg_h        <= '0';
                en_reg_la1_stN  <= (others => '0');
                reset_accum     <= '1';
                l0_done         <= '0';
                last_h_la1_st0  <= '0';
                last_h_la1_st1  <= '0';
                en_reg_o_aux    <= '0';
                result_counter  <= (others => '0');
                en_reg_mem      <= '0';
                start_released  <= '0';
            else
                -- Defaults
                hValid            <= '0';
                en_reg_h          <= '0';
                reset_accum       <= '0';
                en_reg_mem        <= '1';

                -- Shifting enables
                en_reg_la1_stN(0) <= '0';
                en_reg_la1_stN(1) <= en_reg_la1_stN(0);
                en_reg_o_aux      <= last_h_la1_st1;
                last_h_la1_st0    <= '0';
                last_h_la1_st1    <= last_h_la1_st0;
                en_reg_o_aux      <= last_h_la1_st1;


                case current_state is

                    --* s_init ------------------------------------------------------
                    when s_init =>
                        -- disable all stages and wait for start signal
                        done <= '0';
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la0_acc <= '0';
                        en_reg_la1_stN <= (others => '0');
                        l0_done <= '0';
                        reset_accum <= '0'; -- setting this to 0 is importante because otherwise it would stay permanently 1 after reset

                        if start = '1' then
                            -- Defining addresses (read in the next cycle)
                            IM_address      <= std_logic_vector(resize(8 * img + in_row, 7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                            WM0_address     <= std_logic_vector(resize(7 * in_hAddress + in_row, 10)); -- log2(784)=9.6 => 10 bits

                            in_row         <= in_row + 1; -- increment the row
                            en_reg_la0_stN <= (others => '1'); -- enable layer 0
                            next_state     <= s_pipelineFill; -- the pipeline will start to fill up
                        end if;


                    --* s_pipelineFill ----------------------------------------------
                    when s_pipelineFill =>
                        -- Defaults
                        en_reg_la0_stN <= (others => '1');
                        en_reg_la0_acc <= '0';
                        hValid <= '0';
                        
                        -- Defining address for the new row of pixels
                        IM_address <= std_logic_vector(resize(8 * img + in_row, 7));
                        
                        if in_row < 7 then -- there are still pixels to process
                            WM0_address <= std_logic_vector(resize(7 * in_hAddress + in_row, 10)); -- get this row's weights
                        else
                            WM0_address <= (others => '0'); -- reset the WMO_address, new h_Address will come
                        end if;

                        if in_row = 7 then  -- all rows of the image done, go to the next h
                            in_row <= (others => '0');
                            in_hAddress <= in_hAddress + 1;
                        else -- else, go to the next row
                            in_row <= in_row + 1;
                        end if;
                        
                        if layer0_counter = 9 then -- pipeline full
                            en_reg_la0_acc <= '1';  -- store first acc value
                            out_hAddress   <= (others => '0'); -- the first h will be ready (--!activation?)
                            out_row        <= (others => '0');
                            next_state     <= s_pipelineRun; -- the pipeline can run normally now
                        else
                            layer0_counter <= layer0_counter + 1; -- one more stage was filled
                        end if;


                    --* s_pipelineRun -----------------------------------------------
                    when s_pipelineRun =>
                        --* Pipeline input
                        -- Defining addresses
                        IM_address <= std_logic_vector(resize(8 * img + in_row, 7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                        if in_row < 7 then -- there are still pixels to process
                            WM0_address <= std_logic_vector(resize(7 * in_hAddress + in_row, 10)); -- get this row's weights
                        else
                            WM0_address <= (others => '0'); -- reset the WM0_address, new h_Address will come
                        end if;

                        -- Defaults
                        en_reg_la0_stN <= (others => '1');
                        en_reg_la0_acc <= '1';

                        if in_row = 7 then -- if all rows have been processed
                            in_row <= (others => '0'); -- reset the rows
                            if in_hAddress = 127 then  -- check hAddress == 127 (on the last neuron)
                                next_state <= s_pipelineFlush; -- last h, start flushing
                            else
                                in_hAddress <= in_hAddress + 1; -- go to the next h
                            end if;
                        else
                            in_row <= in_row + 1; -- more rows to process
                        end if;


                        --* Pipeline output
                        if out_row = 5 then
                            -- Set WM1_address 2 cycles before h is ready in the register (mem access + input register)
                            WM1_address <= std_logic_vector(out_hAddress);
                            out_row     <= out_row + 1;
                        elsif out_row = 6 then
                            -- Store the new h and reset the accumulator while the memory is at the blank row
                            en_reg_h       <= '1';
                            reset_accum    <= '1';
                            en_reg_la0_acc <= '0';
                            out_row        <= out_row + 1;
                        elsif out_row = 7 then
                            -- hValid delayed 1 cycle after en_reg_h so the new h value is ready to read
                            hValid             <= '1';
                            hAddress_old        <= out_hAddress; -- store the hAddress so it is known by the testbench/top circuit
                            en_reg_la1_stN(0)   <= '1'; -- start layer 1
                            out_hAddress        <= out_hAddress + 1; -- unto the next neuron, this one is done
                            out_row             <= (others => '0'); -- new neuron => reset row counter
                        else
                            out_row <= out_row + 1; -- normal operation, no special actions needed
                        end if;

                    
                    --* s_pipelineFlush ---------------------------------------------
                    when s_pipelineFlush =>
                        -- Defining addresses
                        IM_address <= std_logic_vector(resize(8 * img + in_row, 7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                        WM0_address <= std_logic_vector(resize(7 * in_hAddress + in_row, 10));
                        
                        WM1_address <= std_logic_vector(out_hAddress);

                        if l0_done = '0' then
                            -- exact same operation of l0 as during pipelineRun but without going for next neuron since there is none
                            en_reg_la0_stN <= (others => '1');
                            en_reg_la0_acc <= '1';

                            if out_row = 5 then
                                -- Set WM1_address 2 cycles before h is ready in the register (mem access + input register)
                                WM1_address <= std_logic_vector(out_hAddress);
                                out_row     <= out_row + 1;
                            elsif out_row = 6 then
                                -- Store the new h and reset the accumulator while the memory is at the blank row
                                en_reg_h       <= '1';
                                reset_accum    <= '1';
                                en_reg_la0_acc <= '0';
                                out_row        <= out_row + 1;
                            elsif out_row = 7 then
                                -- hValid delayed 1 cycle after en_reg_h so the new h value is ready to read
                                hValid              <= '1';
                                hAddress_old        <= out_hAddress; -- store the hAddress so it is known by the testbench/top circuit
                                en_reg_la1_stN(0)   <= '1'; -- start layer 1
                                out_row             <= (others => '0'); --! Necessário?
                                
                                if out_hAddress = 127 then -- last neuron 
                                    l0_done         <= '1'; -- signal that la0 is done
                                    en_reg_la0_acc  <= '1'; -- perform the last accumulation
                                    last_h_la1_st0  <= '1'; -- start the last iteration of layer 1
                                else 
                                    out_hAddress <= out_hAddress + 1;
                                end if;
                            else
                                out_row <= out_row + 1; -- wait until last neuron has reached the end of layer 0
                            end if;

                        else    -- layer 0 is done, shut it down
                            en_reg_la0_stN <= (others => '0');
                            en_reg_la0_acc <= '0';
                        end if;

                        if en_reg_o_aux = '1' then -- after required delays for layer 1 processing (enable shifts), result is ready to be calculated
                            result_counter <= (others => '0'); -- reset result counter, it will count the number of cycles needed by the datapath to get the result
                            next_state <= s_getResult;
                        end if; 


                    --* s_getResult -------------------------------------------------
                    when s_getResult =>
                        -- layers done so they can be stopped
                        en_reg_la1_stN <= (others => '0');
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la0_acc <= '0';

                        if result_counter = 1 then  -- after needed delay, it is all done
                            done           <= '1';
                            next_state     <= s_done;
                        else
                            result_counter <= result_counter + 1; -- wait for datapath two stage pipeline on result
                        end if;


                    --* s_done ------------------------------------------------------
                    when s_done => -- idle state, do nothing, just wait for reset
                        done           <= '1';
                        en_reg_la0_stN <= (others => '0');
                        en_reg_la1_stN <= (others => '0');
                        en_reg_la0_acc <= '0';
                        reset_accum    <= '1';
                        
                        if start = '0' then
                            start_released <= '1';
                        elsif start_released = '1' and start = '1' then
                            done           <= '0';
                            l0_done        <= '0';
                            reset_accum    <= '0';  -- accum has been reset already

                            -- Reset indexes and counters
                            in_hAddress    <= (others => '0');
                            in_row         <= "001"; -- not zero because address zero will be set in this cycle already
                            layer0_counter <= (others => '0');

                            -- Set correct addresses and enable stage to allow losing another cycle
                            IM_address      <= std_logic_vector(resize(8 * img, 7));
                            WM0_address     <= (others => '0');
                            en_reg_la0_stN  <= (others => '1');

                            -- We can go directly to filling the pipeline
                            next_state <= s_pipelineFill;
                        end if;
                        

                end case;
            end if;
        end if;
    end process;
    
    -- Connect the signals inside the control unit to the port (needed because of some vhdl rule, it was giving errors in Vidado about reading from outputs)
    IM_address_out     <= IM_address;
    WM0_address_out    <= WM0_address;
    WM1_address_out    <= WM1_address;
    hAddress_buf       <= hAddress_old;
    hValid_out         <= hValid;
    en_reg_la0_stN_out <= en_reg_la0_stN;
    en_reg_la1_stN_out <= en_reg_la1_stN;
    en_reg_o           <= en_reg_o_aux;


end behavioral;