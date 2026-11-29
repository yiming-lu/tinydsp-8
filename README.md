# TinyDSP-8

Configurable fixed-point DSP accelerator for Tiny Tapeout. This independent
repository reuses the supplied Workshop build and test conventions.

- [Interface, command timing and board test](docs/info.md)
- [Dual MAC and FIR evaluation](docs/dual-mac-fir.md)
- [Single-lane implementation and measured results](docs/engineering.md)

## RTL simulation on macOS

Install Icarus Verilog with `brew install icarus-verilog`. Use Python 3.11
and GNU Make.

```sh
python3 -m venv .venv
source .venv/bin/activate
python -m pip install -r test/requirements.txt
EXHAUSTIVE=1 make -C test
python -m cocotb_tools.check_results test/results.xml
```

Omit `EXHAUSTIVE=1` for the shorter smoke regression. The exhaustive option
checks all 65,536 signed operand pairs. Both modes exercise MAC, overflow,
wraparound, saturation, output scaling and activation, byte reads, reset,
and the BUSY write interlock.

## Tiny Tapeout flow

`info.yaml` selects `1x2` and declares a 10 MHz project clock. The build
configuration uses a 100 ns period. The GitHub workflows inherit the
`ttsky26d` action family and use the `sky130A` PDK. The RTL test, GDS,
Precheck, gate-level test, and documentation workflows can be run from the
repository's Actions page once the project is on GitHub.

For gate-level testing, place the final powered netlist in
`test/gate_level_netlist.v` and use the SKY130 PDK root selected by the build.

```sh
PDK_ROOT=/path/to/pdks make -C test GATES=yes
python -m cocotb_tools.check_results test/results.xml
```

Upstream flow reference: [Tiny Tapeout local hardening](https://tinytapeout.com/guides/local-hardening/).
