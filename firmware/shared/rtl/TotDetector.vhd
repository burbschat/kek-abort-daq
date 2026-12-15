-- Description: Time-over-threshold detector. Qualify each pulse at most once.
library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;
use ieee.std_logic_arith.all;

library surf;
use surf.StdRtlPkg.all;

entity TotDetector is
    generic (
        TPD_G        : time                   := 1 ns;
        DATA_WIDTH_G : positive range 1 to 32 := 16);
    port (
        -- ADC data lines
        adcClk     : in  sl;
        adcRst     : in  sl := '0';
        adcDat     : in  slv(DATA_WIDTH_G-1 downto 0);
        -- TOT settings
        enable     : in  sl;
        threshold  : in  slv(DATA_WIDTH_G-1 downto 0);
        hysteresis : in  slv(DATA_WIDTH_G-1 downto 0);
        direction  : in  sl;  -- 0 = above, 1 = below
        cntTrig    : in  slv(31 downto 0);
        -- Monitor outputs (adcClk domain)
        qualify    : out sl;  -- Sample on the edge entering WAIT_RETURN_S.
        stateOut   : out slv(1 downto 0)); -- WAIT_SIGNAL, COUNT_TOT, WAIT_RETURN
end entity TotDetector;

architecture rtl of TotDetector is

    type StateType is (
        WAIT_SIGNAL_S,
        COUNT_TOT_S,
        WAIT_RETURN_S);

    type RegType is record
        state     : StateType;
        dat       : slv(DATA_WIDTH_G-1 downto 0);
        thrTotChk : slv(DATA_WIDTH_G-1 downto 0);
        remaining : slv(31 downto 0);
    end record RegType;

    constant REG_INIT_C : RegType := (
        state     => WAIT_SIGNAL_S,
        dat       => (others => '0'),
        thrTotChk => (others => '0'),
        remaining => (others => '0'));

    signal r : RegType := REG_INIT_C;

    signal startMet : boolean; -- Meets the threshold to start the TOT count-down
    signal returned : boolean; -- Returned to the release-threshold

begin

    -- TOT decision and status outputs
    stateOut <= conv_std_logic_vector(StateType'pos(r.state), stateOut'length);
    startMet <= (direction = '0' and r.dat >= threshold) or
                 (direction = '1' and r.dat <= threshold);
    returned <= (direction = '0' and r.dat <= r.thrTotChk) or
                 (direction = '1' and r.dat >= r.thrTotChk);

    -- Count the pulse only if it is still active on the final sample.
    qualify <= '1' when enable = '1' and adcRst = '0' and r.state = COUNT_TOT_S
                        and r.remaining = 0 and not returned else '0';

    -- TOT state machine
    seq : process (adcClk) is
        variable thrHystExt : slv(DATA_WIDTH_G downto 0);
    begin
        if rising_edge(adcClk) then
            r.dat <= adcDat after TPD_G;
            if adcRst = '1' then
                r <= REG_INIT_C after TPD_G;
            elsif enable = '0' then
                r.state     <= WAIT_SIGNAL_S after TPD_G;
                r.remaining <= (others => '0') after TPD_G;
            else
                case r.state is
                    when WAIT_SIGNAL_S =>
                        if startMet then
                            -- Start the TOT countdown when the signal reaches the threshold.
                            r.remaining <= cntTrig after TPD_G;
                            r.state     <= COUNT_TOT_S after TPD_G;
                            thrHystExt := ('0' & threshold) + ('0' & hysteresis); -- Add but prevent overflow
                            if direction = '0' then
                                if threshold >= hysteresis then
                                    r.thrTotChk <= threshold - hysteresis after TPD_G;
                                else
                                    r.thrTotChk <= (others => '0') after TPD_G;
                                end if;
                            elsif thrHystExt(DATA_WIDTH_G) = '1' then
                                r.thrTotChk <= (others => '1') after TPD_G;
                            else
                                r.thrTotChk <= thrHystExt(DATA_WIDTH_G-1 downto 0) after TPD_G;
                            end if;
                        end if;
                    when COUNT_TOT_S =>
                        -- Count down while the pulse is active.
                        if returned then
                            r.state <= WAIT_SIGNAL_S after TPD_G;
                        elsif r.remaining = 0 then
                            r.state <= WAIT_RETURN_S after TPD_G;
                        else
                            r.remaining <= r.remaining - 1 after TPD_G;
                        end if;

                    when WAIT_RETURN_S =>
                        -- Wait for release so a long pulse is counted only once.
                        if returned then
                            r.state <= WAIT_SIGNAL_S after TPD_G;
                        end if;
                end case;
            end if;
        end if;
    end process seq;

end architecture rtl;
