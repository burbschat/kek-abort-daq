# kek-abort-daq
Very much work in progress firmware for fast beam abort trigger system using a
RedPitaya and suitable beam loss monitors.

Probably at some point fork this into a proper example project adjacent to
say [this](https://github.com/burbschat/Simple-rfsoc-4x2-Example).

Uses [axi-soc-7000-core](https://github.com/burbschat/axi-soc-7000-core) which
aims to be the 7series equivalent of
[axi-soc-ultra-plus-core](https://github.com/slaclab/axi-soc-ultra-plus-core)
(or [axi-soc-versal-core](https://github.com/slaclab/axi-soc-versal-core)).

## Building
### Firmware
`cd` to a target directory like `firmware/targets/AbortTriggerDaqRptyStmlb125_14/`
and run `make bit`. See [ruckus documentation](https://slaclab.github.io/ruckus/index.html)
for further information and available functionality.

### Yocto Linux
Requires firmware build artifacts, specifically the `.xsa` file
(written to `firmware/targets/AbortTriggerDaqRptyStmlb125_14/images`).
Use the `BuildYoctoProject.sh` script in a target directory to run a Yocto
build. The `-f` flag must be used to point to the `.xsa` file.
One may use the `-c` flag to perform a clean build. Most sources are symlinked
into the Yocto project, so a clean build is not necessarily required on every
change.
See the shell script (and the one from the core called by it) for further
available options.

The build script looks for a sstate-cache at `firmware/build/Yocto/sstate-cache`.
Using the cache, the build can significantly save on disk space and reduce
build time (hours down to minutes).
If multiple projects (in different git repositories) are managed, it can be
convenient to symlink `firmware/build/Yocto/sstate-cache` to a central shared
cache location on the used build machine and avoid re-compiling where possible
for all builds on the same machine.

A fresh build may take on the order of hours and use more than 100GB of disk
space.

## Flashing Firmware
### Preparing an SD Card
The build script allows to select between ramdisk and non-ramdisk (static file
system). The former may not work if the image is too large to fit the boards
memory.

The build produces two files prefixed by `.linux.tar.gz` and `.rootfs.tar.gz`.
The latter is only present when building with ramdisk disabled.

`firmware/submodules/axi-soc-7000-core/scripts/CreateDiskImage.sh` can be used
to create a flashable binary image (note that the image size is fixed though,
which may lead to copying over a lot of zeros...).

Preparing an non-ramdisk SD card for now requires manual partitioning.
Here is an example for a SD card partitioning scheme with two partitions.
```
Disk /dev/sdb: 14.48 GiB, 15552479232 bytes, 30375936 sectors
Disk model: MassStorageClass
Units: sectors of 1 * 512 = 512 bytes
Sector size (logical/physical): 512 bytes / 512 bytes
I/O size (minimum/optimal): 512 bytes / 512 bytes
Disklabel type: dos
Disk identifier: 0xa897707b

Device     Boot   Start      End  Sectors   Size Id Type
/dev/sdb1  *       2048   999999   997952 487.3M 83 Linux
/dev/sdb2       1001472 30375935 29374464    14G 83 Linux
```
May format with `fdisk` and then `mkfs.fat`, `mkfs.ext4` for the boot and Linux
root partitions.

The contents of the folder (named `linux`) in the `.linux.tar.gz` file shall be
extracted to the first partition. The included files contain FSBL, bootloader,
bitstream etc. (`BOOT.BIN`,  `boot.scr`,  `image.ub`,  `system.bin`).
Note that the bitstream in the system.bin file is only loaded after Linux boot.
The bootloader may contain a different bitstream which it programs during the
boot.

The contents of the `.rootfs.tar.gz` shall be directly extracted to the second
partition. The included files are everything in the Linux root filesystem.
This might take a little while depending on how fast the used SD card writes.

### Updating an Existing SD Card
Simply overwrite the existing files with their newer counterparts from the
build artifacts. If it is important given files do not exist, make sure to
remove those ofc.

It is possible to do this using `scp`. However, for a non-ramdisk SD card,
updating the root file system while Linux is running technically could lead to
problems (but may work in practice). The boot partition usually can be safely
updated.

In most cases one wishes to updated the bitstream only, which can be done by
simply overwriting the `system.bin` file under in the boot partition mounted at
`/boot/`.
When using a ramdisk only, it is generally safe to update the whole system buy
replacing the files in the boot partition.

## Feature Descriptions
The following may use the terms *register* and *variable* interchangeably as
all available firmware registers are mapped to rogue variables.

### Triggers
This describes the current trigger setup, but the exact configuration may be
subject to change.

All triggers related settings are under the `AbortTrigs` node.
Each type of trigger logic is instantiated for each ADC channel separately. The
corresponding nodes in the rogue tree are named like `<trig type>Trig[<channel
idx>]`. Each trigger type has it's own set of settings. Similar functions are
usually named the same where possible.

#### Enabling Trigger Types/Channels
The logic or of all trigger outputs over all types and channels is taken as the
overall output. However, each trigger type and channel may be
activated/deactivated using the `TriggerOutEn` register available for each
trigger instance.

There further is an overall output gate for the abort request signal output:
`AbortTrigs.AbortReqEn`. This must be set to 1 to let any abort requests
through.
The buffers however are not triggered of this but rather a non vetoed, delayed
trigger. **TODO**: Probably want the veto for the buffer dump as well, right?
Fix this...

Triggers of all available types must be individually armed by writing `0x1` to
the corresponding `Arm` register (under each trigger type/channel node).
To disarm a trigger, write `0x0` to the `Arm` register.
By default a trigger disarms after firing. To auto re-arm after firing, set the
`KeepArm` register to `0x1`.

Triggers of all available types can be forced from software by writing `0x1` to
the corresponding `ForceTrig` registers or running the `ForceTrigCmd` command
(which does just the same).

One may observe the `state` register of each trigger to see if it is in idle,
armed or otherwise stuck (there is a hysteresis wait state as well).

##### Threshold Trigger
Simple threshold trigger, with hysteresis. The settings should be obvious from
the variable names.

##### Time Over Threshold Trigger
Similar to the threshold trigger but only fires after the threshold was crossed
(and stayed crossed) for a given time.
Threshold and hysteresis settings should be obvious.
The time over threshold (TOT) can be set using the `TotCountTrig` or `TotUs`
(scaled version of the former) variables.
Technically if TOT is set to zero, this is (or should be) equivalent to the
threshold trigger.

##### Revolution Synchronous Integration Trigger
Considerably more complicated, assumes that a revolution signal is available,
only implemented but not tested so far.
A detailled description will be added later.

#### Trigger Delay
As the ring buffers are stopped for readout immediately after the trigger
arrives, no data after the trigger is recorded. In order to allow for data
acquisition after the trigger, a delay (or holdoff) functionality has been
added.
The `TrigDly` and `TrigDlyUs` (scaled version of the former) can be used to set
the delay which dictates how much time to wait until forwarding the trigger (to
the ring buffers).

#### Injection Veto
There is a injection veto input already implemented but not yet functional
without an external connection. The veto delay and window length can be set.

#### Buffer Readout Rate
A rate limiter is included in the firmware to avoid extremely high data rates
when adjusting the trigger conditions, which could lead to a trigger being
constantly output (if the set condition is always true and `KeepArm` is set).

#### Dummy Triggers for Rate Measurements
To determine reasonable trigger settings, the whole trigger module including
all trigger types, veto, etc. is duplicated and its output connected to a pulse
rate counter. This can be used to check a given trigger configuration during
actual operations to see if it works as expected or just try out different
trigger settings before using them for an actual beam abort.
The related nodes are `RateCounter` and `AbortTrigsRateCount` under the
`Application` node.

Note that the rate counter is connected to the vetoed and gated output from the
`AbortTrigs` module, just as the real abort would be. This implies that one
must make sure to enable the trigger outputs by setting the corresponding
`TriggerOutEn` registers as well as the overall
`AbortTrigsRateCount.AbortReqEn` gate.

## Other Notes
### Shutting Down
The RedPitaya board does not have proper power management that could power down
the SoC, so a `shutdown` command will not work (behaves like `reboot`). The
closest thing to a shutdown is the `halt` command. Which shuts down Linux and
halts the CPU (but does not completely power down).

### Serial Console
Using `cu` with flags as follows works.
```sh
cu --line /dev/ttyUSB0 --speed 115200 --parity=none
```

### Ideas for Saving Resources
Resources on the FPGA are limited. Here is a collection of ideas for maybe
saving some of them:

1) [x] Consolidate duplicated AxilAsyncs into one async upstream of a crossbar
2) Reduce DMA AXI interfaces width/clock speed
3) Reduce data lines for trigger processing from 16 to 14 as the lower ones are
unused anyways
