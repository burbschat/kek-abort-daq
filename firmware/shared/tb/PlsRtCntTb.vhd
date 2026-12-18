library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;

library surf;
use surf.StdRtlPkg.all;
use surf.AxiLitePkg.all;
use surf.SsiPkg.all;

entity PlsRtCntTb is end PlsRtCntTb;

architecture testbed of PlsRtCntTb is

    constant ADC_CLK_PERIOD_C  : time := 8 ns;
    constant AXIL_CLK_PERIOD_C : time := 10 ns;
    constant TPD_C             : time := ADC_CLK_PERIOD_C/4;

    type RegType is record
        cnt : slv(15 downto 0);
        sig : sl;
    end record;

    constant REG_INIT_C : RegType := (
        cnt => (others => '0'),
        sig => '0');

    signal r   : RegType := REG_INIT_C;
    signal rin : RegType;

    signal adcClk  : sl := '0';
    signal adcRst  : sl := '1';
    signal axilClk : sl := '0';
    signal axilRst : sl := '1';

    signal axilSetupDone : sl := '0';

    signal axilWriteMaster : AxiLiteWriteMasterType := AXI_LITE_WRITE_MASTER_INIT_C;
    signal axilWriteSlave  : AxiLiteWriteSlaveType  := AXI_LITE_WRITE_SLAVE_INIT_C;
    signal axilReadMaster  : AxiLiteReadMasterType  := AXI_LITE_READ_MASTER_INIT_C;
    signal axilReadSlave   : AxiLiteReadSlaveType   := AXI_LITE_READ_SLAVE_INIT_C;

begin

    ---------------------------
    -- Generate clock and reset
    ---------------------------
    U_DataClkRst : entity surf.ClkRst
        generic map (
            CLK_PERIOD_G      => ADC_CLK_PERIOD_C,
            RST_START_DELAY_G => 0 ns,  -- Wait this long into simulation before asserting reset
            RST_HOLD_TIME_G   => 1000 ns)  -- Hold reset for this long
        port map (
            clkP => adcClk,
            clkN => open,
            rst  => adcRst,
            rstL => open);

    U_AxiClkRst : entity surf.ClkRst
        generic map (
            CLK_PERIOD_G      => AXIL_CLK_PERIOD_C,
            RST_START_DELAY_G => 0 ns,  -- Wait this long into simulation before asserting reset
            RST_HOLD_TIME_G   => 1000 ns)  -- Hold reset for this long
        port map (
            clkP => axilClk,
            clkN => open,
            rst  => axilRst,
            rstL => open);

    --------------------------
    -- Design Under Test (DUT)
    --------------------------

    U_PlsRtCnt : entity work.PlsRtCnt
        generic map(
            TPD_G           => TPD_C,
            COMMON_CLK_G    => false,
            NUM_ADDR_BITS_G => 24)
        port map(
            -- ADC data lines
            clk             => adcClk,
            rst             => '0',
            -- Signal to count pulses on (synchronous to clk)
            sig             => r.sig,
            -- AXI-Lite Interface (axilClk domain)
            axilClk         => axilClk,
            axilRst         => axilRst,
            axilWriteMaster => axilWriteMaster,
            axilWriteSlave  => axilWriteSlave,
            axilReadMaster  => axilReadMaster,
            axilReadSlave   => axilReadSlave);


    axil : process is
        variable debugData  : slv(31 downto 0) := (others => '0');
        variable sigCntRead : slv(31 downto 0) := (others => '0');
        variable cycCntRead : slv(63 downto 0) := (others => '0');
    begin
        ------------------------------------------
        -- Wait for the AXI-Lite reset to complete
        ------------------------------------------
        wait until axilRst = '1';
        wait until axilRst = '0';

        --------------------------------------
        -- Axi reads/writes (block until done)
        --------------------------------------

        wait for 50 ns;  -- First write does not register immediately after reset...

        -- Enable the counting module and set to count only rising edges
        axiLiteBusSimWrite (axilClk, axilWriteMaster, axilWriteSlave, x"0000_0000", b"0011", true);
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_0000", debugData, true);

        axilSetupDone <= '1';

        wait for 300 ns;

        -- Stop counting
        axiLiteBusSimWrite (axilClk, axilWriteMaster, axilWriteSlave, x"0000_0000", b"0010", true);
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_0000", debugData, true);

        -- Read the counters
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_0008", sigCntRead, true);
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_000C", cycCntRead(31 downto 0), true);
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_0010", cycCntRead(63 downto 32), true);

        -- Clear the counters
        axiLiteBusSimWrite (axilClk, axilWriteMaster, axilWriteSlave, x"0000_0004", x"0000_0001", true);

        -- Restart counters, now counting the high cycles instead of edges
        axiLiteBusSimWrite (axilClk, axilWriteMaster, axilWriteSlave, x"0000_0000", b"0001", true);
        axiLiteBusSimRead (axilClk, axilReadMaster, axilReadSlave, x"0000_0000", debugData, true);

    end process axil;


    comb : process (r, adcRst, axilSetupDone) is
        variable v : RegType;
    begin

        -- Latch the current value
        v := r;

        -- Reset the strobes
        -- v.foo := '0';

        -- Increment the counter
        v.cnt := r.cnt + 1;

        -- Pulse the signal every other cycle
        -- v.sig := r.cnt(0);

        -- Pulse every few cycles but stay high between them
        v.sig := r.cnt(2);

        -- Synchronous Reset
        -- Keep reset until configuration over axil done
        if (adcRst = '1') or (axilSetupDone = '0') then
            v := REG_INIT_C;
        end if;

        -- Register the variable for next clock cycle
        rin <= v;

    end process comb;

    seq : process (adcClk) is
    begin
        if (rising_edge(adcClk)) then
            r <= rin after TPD_C;
        end if;
    end process seq;

end testbed;
