library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;

library surf;
use surf.StdRtlPkg.all;
use surf.AxiLitePkg.all;

entity PlsRtCnt is
    generic (
        TPD_G           : time    := 1 ns;
        COMMON_CLK_G    : boolean := false;
        NUM_ADDR_BITS_G : positive);  -- Number of AXI-Lite address bits in the Subordinate
    port (
        -- Clock and reset
        clk             : in  sl;
        rst             : in  sl := '0';
        -- Signal to count pulses on (synchronous to clk)
        sig             : in  sl;
        -- AXI-Lite Interface (top module appClk domain, this module axilClk domain)
        axilClk         : in  sl;
        axilRst         : in  sl := '0';
        axilWriteMaster : in  AxiLiteWriteMasterType;
        axilWriteSlave  : out AxiLiteWriteSlaveType;
        axilReadMaster  : in  AxiLiteReadMasterType;
        axilReadSlave   : out AxiLiteReadSlaveType);
end entity PlsRtCnt;

architecture rtl of PlsRtCnt is

    type RegType is record
        enable         : sl;
        sig            : sl;            -- Latched value of input signal
        cntEdges       : sl;  -- If set, only count when last cylce had sig low
        edgeDir        : sl;  -- 0 to count rising, 1 to count falling
        sigCnt         : slv(31 downto 0);
        -- Use 64 bit counter for cycles as we may want to measure for
        -- something on the order of days. This should allow for measurements
        -- of up to 2**64 / 125e6 MHz / (24 * 60 * 60 s/day) ~= 1708031 days
        -- (i.e. enough).
        cycCnt         : slv(63 downto 0);
        clearCnt       : sl;
        axilReadSlave  : AxiLiteReadSlaveType;
        axilWriteSlave : AxiLiteWriteSlaveType;
    end record RegType;

    constant REG_INIT_C : RegType := (
        enable         => '0',
        sig            => '0',
        cntEdges       => '0',
        edgeDir        => '0',
        sigCnt         => (others => '0'),
        cycCnt         => (others => '0'),
        clearCnt       => '0',
        axilReadSlave  => AXI_LITE_READ_SLAVE_INIT_C,
        axilWriteSlave => AXI_LITE_WRITE_SLAVE_INIT_C);

    signal r   : RegType := REG_INIT_C;
    signal rin : RegType;

    signal axilAdcReadMaster  : AxiLiteReadMasterType;
    signal axilAdcReadSlave   : AxiLiteReadSlaveType;
    signal axilAdcWriteMaster : AxiLiteWriteMasterType;
    signal axilAdcWriteSlave  : AxiLiteWriteSlaveType;


begin

    -- Easiest to synchronize the whole AXI interface to the adcClk domain and to
    -- all the register definitions there
    U_AxiLiteAsync : entity surf.AxiLiteAsync
        generic map (
            TPD_G           => TPD_G,
            COMMON_CLK_G    => COMMON_CLK_G,
            NUM_ADDR_BITS_G => NUM_ADDR_BITS_G)
        port map (
            -- Slave interface (axilClk domain)
            sAxiClk         => axilClk,
            sAxiClkRst      => axilRst,
            sAxiReadMaster  => axilReadMaster,
            sAxiReadSlave   => axilReadSlave,
            sAxiWriteMaster => axilWriteMaster,
            sAxiWriteSlave  => axilWriteSlave,
            -- Master interface (adcClk domain)
            mAxiClk         => clk,
            mAxiClkRst      => rst,
            mAxiReadMaster  => axilAdcReadMaster,
            mAxiReadSlave   => axilAdcReadSlave,
            mAxiWriteMaster => axilAdcWriteMaster,
            mAxiWriteSlave  => axilAdcWriteSlave);

    comb : process (axilAdcReadMaster, axilAdcWriteMaster, r, rst, sig) is
        variable v      : RegType;
        variable axilEp : AxiLiteEndPointType;
    begin
        -- Latch the current value
        v := r;

        -- Register input signal value
        v.sig := sig;

        -- Reset strobe
        v.clearCnt := '0';

        ----------------------------------------------------------------------
        --                AXI-Lite Register Logic
        ----------------------------------------------------------------------

        -- Determine the transaction type
        axiSlaveWaitTxn(axilEp, axilAdcWriteMaster, axilAdcReadMaster, v.axilWriteSlave, v.axilReadSlave);

        --------------------
        -- Map the registers
        --------------------

        axiSlaveRegister (axilEp, x"00", 0, v.enable);   -- Enable counting
        axiSlaveRegister (axilEp, x"00", 1, v.cntEdges);  -- Set to only count edges
        axiSlaveRegister (axilEp, x"00", 2, v.edgeDir);  -- Set direction of edge to count if cntEdges is set
        axiSlaveRegister (axilEp, x"04", 0, v.clearCnt);  -- Clear both counters
        axiSlaveRegisterR(axilEp, x"08", 0, r.sigCnt);
        axiSlaveRegisterR(axilEp, x"0C", 0, r.cycCnt(31 downto 0));
        axiSlaveRegisterR(axilEp, x"10", 0, r.cycCnt(63 downto 32));

        -- Closeout the transaction
        axiSlaveDefault(axilEp, v.axilWriteSlave, v.axilReadSlave, AXI_RESP_DECERR_C);

        ----------------------------------------------------------------------

        -- Increment or reset counters
        if r.clearCnt = '1' then
            v.cycCnt := (others => '0');
            v.sigCnt := (others => '0');
        else
            -- Only increment the counters when this module is enabled
            if r.enable = '1' then
                v.cycCnt := r.cycCnt + 1;

                if r.cntEdges = '1' then
                    -- Increment signal count only when it was low in the last
                    -- cycle, i.e. only when there is a rising edge.
                    if (r.sig = r.edgeDir) and (sig = not r.edgeDir) then
                        v.sigCnt := r.sigCnt + 1;
                    end if;
                else
                    -- Increment signal count when the signal was high in this
                    -- cycle.
                    if sig = '1' then
                        v.sigCnt := r.sigCnt + 1;
                    end if;
                end if;
            end if;
        end if;

        ----------------------------------------------------------------------

        -- Outputs
        axilAdcWriteSlave <= r.axilWriteSlave;
        axilAdcReadSlave  <= r.axilReadSlave;

        -- Synchronous Reset
        if rst = '1' then
            v := REG_INIT_C;
        end if;

        -- Register the variable for next clock cycle
        rin <= v;

    end process comb;

    seq : process (clk) is
    begin
        if rising_edge(clk) then
            r <= rin after TPD_G;
        end if;
    end process seq;

end architecture rtl;
