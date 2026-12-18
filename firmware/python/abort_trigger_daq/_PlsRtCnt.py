import pyrogue as pr


class PlsRtCnt(pr.Device):
    def __init__(self, clkFreq, pollInterval=1, **kwargs):
        super().__init__(**kwargs)

        self._edgeDirEnum = {
            0x0: "RISING",
            0x1: "FALLING",
        }

        self.add(
            pr.RemoteVariable(
                name="Enable",
                description="Enable counting",
                offset=0x0,
                bitOffset=0,
                bitSize=1,
                mode="RW",
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="CountEdges",
                description="Set to count only edges (rising or falling). If not set, high cycles are counted.",
                offset=0x0,
                bitOffset=1,
                bitSize=1,
                mode="RW",
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="EdgeDir",
                description="Set edge direction to use when CountEdges is set (0=rising, 1=falling)",
                offset=0x0,
                bitOffset=2,
                bitSize=1,
                mode="RW",
                enum=self._edgeDirEnum,
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="ClearCounts",
                description="Write 1 to clear all counters",
                offset=0x4,
                bitOffset=0,
                bitSize=1,
                mode="WO",
                hidden=False,
            )
        )

        @self.command()
        def ClearCountsCmd():
            self.ClearCounts.set(1)

        self.add(
            pr.RemoteVariable(
                name="SignalCount",
                description="Number of counted signal cycles (high cycles or edges depending on value of CountEdges)",
                offset=0x8,
                bitSize=32,
                mode="RO",
                disp="{:d}",
                pollInterval=pollInterval,
                hidden=False,
            )
        )

        self.add(
            pr.RemoteVariable(
                name="CycleCount",
                description="Number of so far elapsed cycles during signal counting",
                offset=0xC,
                # I assume setting 64 here just reads the next register to get
                # the upper bits?
                bitSize=64,
                mode="RO",
                disp="{:d}",
                pollInterval=pollInterval,
                hidden=False,
            )
        )

        self.add(
            pr.LinkVariable(
                name="ElapsedSeconds",
                description="Number of so far elapsed seconds during signal counting",
                mode="RO",
                units="s",
                dependencies=[self.CycleCount],
                linkedGet=lambda: self.CycleCount.value() / clkFreq,
            )
        )

        self.add(
            pr.LinkVariable(
                name="Rate",
                description="Rate of counted signals in the measuring period (cycle count / elapsed seconds)",
                mode="RO",
                units="Hz",
                disp="{:.6g}",
                dependencies=[self.SignalCount, self.ElapsedSeconds],
                linkedGet=lambda: self.SignalCount.value() / (self.ElapsedSeconds.value() or float("nan")),
            )
        )
