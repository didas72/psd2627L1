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

    type fsm_state is (s_pipelineFill, s_pipelineRun, s_pipelineFlush); --! Voltar a colocar o s_getResult

    signal current_state, next_state : fsm_state;
    signal layer0_counter : unsigned(3 downto 0) := (others => '0'); -- 7 layers of adders + 1 multiplier
    signal read_done : std_logic;
    signal row : unsigned(2 downto 0) := (others => '0'); -- each image has 7 rows (784 pixels / 112) + 1 empty
    signal IM_address : std_logic_vector(6 downto 0);
    signal WM0_address : std_logic_vector(9 downto 0);
    signal WM1_address : std_logic_vector(6 downto 0);
    signal hValid : std_logic;
    signal hAddress, hAddress_old : unsigned(6 downto 0);
    signal en_reg_la0_stN  : std_logic_vector(7 downto 0) := (others => '0'); -- enables of all stages of layer 0
    signal en_reg_la1_stN  : std_logic_vector(1 downto 0);

begin

    process (next_state)
    begin
        current_state <= next_state;
    end process;


    process (clk)
    begin
        if rising_edge(clk) then

            if reset = '1' then
                next_state <= s_pipelineFill;
            else
                case current_state is

                    --* s_pipelineFill --------------------------------------------------
                    when s_pipelineFill =>
                        -- Defining addresses
                        IM_address <= std_logic_vector(resize(8 * img + row, 7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                        WM0_address <= std_logic_vector(resize(7 * hAddress + row, 10));
                        WM1_address <= std_logic_vector(hAddress);
                        
                        -- Defaults
                        hValid <= '0';
                        en_reg_la0_stN <= (others => '0');
                 
                        hAddress <= (others => '0');

                        if start = '1' then
                            read_done <= '1'; -- setting it now allows it to be read as done in the next cycle
                        end if;

                        --* Layer 0
                        if read_done = '1' then -- first data is ready, operation can begin
                            layer0_counter <= layer0_counter+1;
                            en_reg_la0_stN <= (others => '1');
                            en_reg_la0_acc <= '1';
                            row <= row+1;
                        end if;

                        --! REVER, tenho de ficar neste estado até os stages estarem todos cheios. Só a partir daí é que a cada ciclo, chega um valor novo ao accumulator.
                        if layer0_counter = 6 then
                            next_state <= s_pipelineRun; --* pipeline filled, go to "run" state
                        end if;



                    --* s_pipelineRun ---------------------------------------------------
                    when s_pipelineRun =>
                        -- Defining addresses
                        IM_address <= std_logic_vector(resize(8 * img + row,7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                        WM0_address <= std_logic_vector(resize(7 * hAddress + row, 10));
                        WM1_address <= std_logic_vector(hAddress);
                        
                        -- Defaults
                        hValid <= '0';
                        en_reg_h <= '0';
                        en_reg_la0_acc <= '1';
                        reset_accum <= '0';
                        

                        --* Layer 0
                        en_reg_la0_stN <= (others => '1');

                        if row = 7 then -- if all rows have been processed, store the value+address of h and reset the counter
                            if hAddress = 127 then  -- Check hAddress == 127
                                next_state <= s_pipelineFlush;  --* Change state
                            end if;
                            en_reg_h <= '1';
                            hValid <= '1';
                            hAddress_old <= hAddress;
                            hAddress <= hAddress+1;
                            reset_accum <= '1';
                            row <= "000";
                        end if;
                        row <= row+1;


                        --* Layer 1
                        if hValid = '1' then
                            en_reg_la1_stN(0) <= '1';
                        else
                            en_reg_la1_stN(0) <= '0';
                        end if;

                        if en_reg_la1_stN(0) = '1' then
                            en_reg_la1_stN(1) <= '1';
                        else
                            en_reg_la1_stN(1) <= '0';
                        end if;

                        if en_reg_la1_stN(1) <= '1' then
                            en_reg_o <= '1';
                        else
                            en_reg_o <= '0';
                        end if;


                    
                    --* s_pipelineFlush -------------------------------------------------
                    when s_pipelineFlush =>
                        -- Defining addresses
                        IM_address <= std_logic_vector(resize(8 * img + row, 7)); -- k/112 is converted into "row" since the pixels are processed 1 row at a time (112 pixels per row)
                        WM0_address <= std_logic_vector(resize(7 * hAddress + row, 10));
                        WM1_address <= std_logic_vector(hAddress);

                        --* Layer 0
                        en_reg_la0_stN <= (others => '1');

                        if row = 7 then -- if all rows have been processed, store the value+address of h and reset the counter
                            en_reg_h <= '1';
                            hValid <= '1';
                            hAddress_old <= hAddress;
                        end if;

                        --* Layer 1
                        if hValid = '1' then
                            en_reg_la1_stN(0) <= '1';
                        else
                            en_reg_la1_stN(0) <= '0';
                        end if;

                        if en_reg_la1_stN(0) = '1' then
                            en_reg_la1_stN(1) <= '1';
                        else
                            en_reg_la1_stN(1) <= '0';
                        end if;

                        if en_reg_la1_stN(1) <= '1' then
                            en_reg_o <= '1';
                            
                            --next_state <= s_getResult;  --* Change state
                        else
                            en_reg_o <= '0';
                        end if;



                    --* s_getResult -------------------------------------------------
                    --when s_getResult =>
                    --! FINISH THIS WHEN COMPARATORS ARE READY
                    
                        
                end case;
            end if;
        end if;
    end process;
    
    IM_address_out <= IM_address;
    WM0_address_out <= WM0_address;
    WM1_address_out <= WM1_address;
    hAddress_out <= hAddress_old; 
    hValid_out <= hValid;
    en_reg_la0_stN_out <= en_reg_la0_stN;
    en_reg_la1_stN_out <= en_reg_la1_stN;

end behavioral;