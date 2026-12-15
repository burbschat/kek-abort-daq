import pyrogue as pr


class TotMonitor(pr.Device):
    def __init__(self, clkFreq, **kwargs):
        super().__init__(**kwargs)

        self._trigStatesEnum = {
            0x0: "WAIT_SIGNAL",
            0x1: "COUNT_TOT",
            0x2: "WAIT_RETURN",
        }

        self._trigDirectionsEnum = {
            0x0: "ABOVE",
            0x1: "BELOW",
        }

        # Signals in firmware scale with DATA_WIDTH_G but for registers
        # we don't care as they are layed out to always be 32 bit and the
        # unused bits return 0.
        self.add(
            pr.RemoteVariable(
                name="Threshold",
                description="Threshold for monitor TOT.",
                offset=0x00,
                bitSize=32,
                mode="RW",
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="Hysteresis",
                description="Hysteresis around the threshold.",
                offset=0x04,
                bitSize=32,
                mode="RW",
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="Direction",
                description="Pulse direction to monitor (0=above threshold, 1=below threshold).",
                offset=0x08,
                bitOffset=0,
                bitSize=1,
                mode="RW",
                enum=self._trigDirectionsEnum,
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="CountEnable",
                description="Set to 0 to freeze both counters and discard any pulse in progress.",
                offset=0x08,
                bitOffset=1,
                bitSize=1,
                mode="RW",
                hidden=False,
            )
        )

        # Current TOT state
        self.add(
            pr.RemoteVariable(
                name="State",
                description="Current TOT state (WAIT_SIGNAL, COUNT_TOT, WAIT_RETURN)",
                offset=0x08,
                bitOffset=2,
                bitSize=2,
                mode="RO",
                enum=self._trigStatesEnum,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="TotCountTrig",
                description="Preset value for time over threshold counter used in monitor logic",
                offset=0x0C,
                bitSize=32,
                mode="RW",
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="ClearCounters",
                description="Write 1 to clear the pulse count and live ADC cycles.",
                offset=0x10,
                bitSize=1,
                mode="WO",
                hidden=False,
            )
        )

        # Counters
        self.add(
            pr.RemoteVariable(
                name="CandidateCount",
                description="TOT pulse count",
                offset=0x14,
                bitSize=32,
                mode="RO",
                disp="{:d}",
                pollInterval=1,
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="ElapsedCycles",
                description="ADC clock cycles counted while enabled.",
                offset=0x18,
                bitSize=64,
                mode="RO",
                disp="{:d}",
                pollInterval=1,
                hidden=False,
            )
        )

        self.add(
            pr.LinkVariable(
                name="ElapsedSeconds",
                description="Elapsed time while counting is enabled.",
                mode="RO",
                units="s",
                dependencies=[self.ElapsedCycles],
                linkedGet=lambda: self.ElapsedCycles.value() / clkFreq,
            )
        )

        self.add(
            pr.LinkVariable(
                name="AverageRate",
                description="Average TOT pulse rate per enabled second since the last clear.",
                mode="RO",
                units="Hz",
                disp="{:.6g}",
                dependencies=[self.CandidateCount, self.ElapsedSeconds],
                linkedGet=lambda: self.CandidateCount.value() / (self.ElapsedSeconds.value() or float("nan")),
            )
        )
