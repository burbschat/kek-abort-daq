-- Description: Count qualifying TOT pulses independently of the abort trigger settings.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

library surf;
use surf.StdRtlPkg.all;
use surf.AxiLitePkg.all;

entity TotMonitor is
    generic (
        TPD_G           : time                   := 1 ns;
        COMMON_CLK_G    : boolean                := false;
        DATA_WIDTH_G    : positive range 1 to 32 := 16;
        NUM_ADDR_BITS_G : positive); -- Number of AXI-Lite address bits in the Subordinate
    port (
        -- ADC data lines
        adcClk          : in  sl;
        adcRst          : in  sl := '0';
        adcDat          : in  slv(DATA_WIDTH_G-1 downto 0);
        -- Monitor outputs (adcClk domain)
        candidateCount  : out slv(31 downto 0);
        elapsedCycles   : out slv(63 downto 0);
        -- AXI-Lite Interface (top module appClk domain, this module axilClk domain)
        axilClk         : in  sl;
        axilRst         : in  sl := '0';
        axilWriteMaster : in  AxiLiteWriteMasterType;
        axilWriteSlave  : out AxiLiteWriteSlaveType;
        axilReadMaster  : in  AxiLiteReadMasterType;
        axilReadSlave   : out AxiLiteReadSlaveType);
end entity TotMonitor;

architecture rtl of TotMonitor is

    -- Configuration and AXI response registers, separate from the monitor state.
    type RegType is record
        thr            : slv(DATA_WIDTH_G-1 downto 0);
        hyst           : slv(DATA_WIDTH_G-1 downto 0);
        dir            : sl;
        enable         : sl;
        cntTrig        : slv(31 downto 0);
        clearCnt       : sl;
        axilReadSlave  : AxiLiteReadSlaveType;
        axilWriteSlave : AxiLiteWriteSlaveType;
    end record RegType;

    constant REG_INIT_C : RegType := (
        thr            => (others => '0'),
        hyst           => (others => '0'),
        dir            => '0',
        enable         => '0',
        cntTrig        => (others => '0'),
        clearCnt       => '0',
        axilReadSlave  => AXI_LITE_READ_SLAVE_INIT_C,
        axilWriteSlave => AXI_LITE_WRITE_SLAVE_INIT_C);

    signal r   : RegType := REG_INIT_C;
    signal rin : RegType;

    signal axilAdcReadMaster  : AxiLiteReadMasterType;
    signal axilAdcReadSlave   : AxiLiteReadSlaveType;
    signal axilAdcWriteMaster : AxiLiteWriteMasterType;
    signal axilAdcWriteSlave  : AxiLiteWriteSlaveType;

    signal countEn       : sl;
    signal qualify       : sl;
    signal totState      : slv(1 downto 0);  -- TOT state for AXI-Lite readback

    signal candidateCnt : unsigned(31 downto 0) := (others => '0');
    signal cycleCnt     : unsigned(63 downto 0) := (others => '0');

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
            mAxiClk         => adcClk,
            mAxiClkRst      => adcRst,
            mAxiReadMaster  => axilAdcReadMaster,
            mAxiReadSlave   => axilAdcReadSlave,
            mAxiWriteMaster => axilAdcWriteMaster,
            mAxiWriteSlave  => axilAdcWriteSlave);

    comb : process (axilAdcReadMaster, axilAdcWriteMaster, r, totState, candidateCnt, cycleCnt) is
        variable v      : RegType;
        variable axilEp : AxiLiteEndPointType;
    begin
        -- Latch the current value
        v := r;

        -- Reset strobe
        v.clearCnt := '0';

        -- Determine the transaction type
        axiSlaveWaitTxn(axilEp, axilAdcWriteMaster, axilAdcReadMaster, v.axilWriteSlave, v.axilReadSlave);
        -------------------------
        -- Map the read/write registers
        -------------------------
        axiSlaveRegister (axilEp, x"00", 0, v.thr); -- Threshold
        axiSlaveRegister (axilEp, x"04", 0, v.hyst); -- Hysteresis
        axiSlaveRegister (axilEp, x"08", 0, v.dir);  -- Direction (0 = above, 1 = below)
        axiSlaveRegister (axilEp, x"08", 1, v.enable); -- Count enable
        axiSlaveRegisterR(axilEp, x"08", 2, totState); -- Current TOT state (WAIT_SIGNAL, COUNT_TOT, WAIT_RETURN)
        axiSlaveRegister (axilEp, x"0C", 0, v.cntTrig);  -- Set TOT count-down
        axiSlaveRegister (axilEp, x"10", 0, v.clearCnt);  -- Clear both counters
        axiSlaveRegisterR(axilEp, x"14", 0, slv(candidateCnt));  -- TOT pulse count
        axiSlaveRegisterR(axilEp, x"18", 0, slv(cycleCnt(31 downto 0)));  -- ADC cycles
        axiSlaveRegisterR(axilEp, x"1C", 0, slv(cycleCnt(63 downto 32)));  -- ADC cycles

        -- Closeout the transaction
        axiSlaveDefault(axilEp, v.axilWriteSlave, v.axilReadSlave, AXI_RESP_DECERR_C);

        -- Outputs
        axilAdcWriteSlave <= r.axilWriteSlave;
        axilAdcReadSlave  <= r.axilReadSlave;

        rin <= v;
    end process comb;

    -------------------------------
    -- Time over threshold detector
    -------------------------------

    countEn <= r.enable and not r.clearCnt;

    U_TotDetector : entity work.TotDetector
        generic map (
            TPD_G        => TPD_G,
            DATA_WIDTH_G => DATA_WIDTH_G)
        port map (
            adcClk     => adcClk,
            adcRst     => adcRst,
            adcDat     => adcDat,
            -- Monitor configuration
            enable     => countEn, -- Enable TOT monitor
            threshold  => r.thr,
            hysteresis => r.hyst,
            direction  => r.dir,
            cntTrig    => r.cntTrig,
            -- Output
            qualify    => qualify, -- Pass the TOT requirement
            stateOut   => totState -- Current TOT state (WAIT_SIGNAL, COUNT_TOT, WAIT_RETURN)
            );

    ----------------------------------
    -- Configuration and rate counters
    ----------------------------------

    seq : process (adcClk) is
    begin
        if rising_edge(adcClk) then
            if adcRst = '1' then
                r <= REG_INIT_C after TPD_G;
            else
                r <= rin after TPD_G;
            end if;

            if adcRst = '1' or r.clearCnt = '1' then
                candidateCnt <= (others => '0') after TPD_G;
                cycleCnt     <= (others => '0') after TPD_G;
            elsif countEn = '1' then
                cycleCnt <= cycleCnt + 1 after TPD_G;
                if qualify = '1' then
                    candidateCnt <= candidateCnt + 1 after TPD_G;
                end if;
            end if;
        end if;
    end process seq;

    candidateCount <= slv(candidateCnt);
    elapsedCycles  <= slv(cycleCnt);

end architecture rtl;
