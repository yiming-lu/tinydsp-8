# TinyDSP-8 engineering report
This report documents the single-lane baseline. See [dual-lane evaluation](dual-mac-fir.md) for this branch.

## Architecture

| Block | RTL | Width and implementation |
| --- | --- | --- |
| Tiny Tapeout wrapper and command FSM | `src/project.v` | 8-bit data bus, 3-bit address, synchronous writes and combinational reads. FSM transitions IDLE → MULTIPLY → COMMIT. |
| Signed multiplier | `src/mul8_iter.v` | Two signed 8-bit inputs and exact signed 16-bit product. Reuses a 9-bit add/subtract datapath. |
| Accumulator | `src/project.v` | Signed 24-bit register with wraparound or saturation. Sign-based overflow detection operates on the 24-bit sum. |
| Output formatting | `src/project.v` | 24-bit arithmetic right shift, optional ReLU and optional signed 8-bit clipping with sign extension. |

The optimized multiplier starts with zero in the high byte of the 16-bit
partial register and B in its low byte. Each step conditionally adds signed A
to the high byte and shifts the combined register right. It subtracts on the
eighth step if B's sign bit is set. A ninth bit on the sum retains the sign and
supports an intermediate magnitude of 128. The top-level product register
separates the multiply path from the 24-bit MAC update. The result formatter
is on the read path, so changes to the output scale or activation do not affect
accumulated values. The peak core issue rate is 1 million operations/s at
10 MHz, when operands are already loaded.

## Verification and optimization

The supplied example ZIP was inspected in place. It contains a 4-bit ALU,
Verilog top-level wrapper, Tiny Tapeout metadata, Cocotb harness, and workflow
examples. Its GDS workflow targeted TTSKY26d on sky130A. This project uses an
independent Git history. The original ZIP and any Barrel Shifter working tree
were left intact.

Both the first and optimized iterations passed all 65,536 signed operand
pairs and the control/configuration and MAC regression suites with Icarus
Verilog 11.0 and Cocotb 2.0.1. The tests drive the external pins and check
8 multiply edges plus 1 commit edge, writes during BUSY, enable pauses, reset,
byte selection, positive and negative accumulation limits, and formatting.
The independent Python golden model uses full precision integer multiplication
and explicit truncation or saturation. Default gate-level coverage uses
121 directed and 256 seeded random products plus both other suites.

| Iterative multiplier implementation | Mapped cells | Mapped cell area |
| --- | ---: | ---: |
| 16-bit left-shifting term and sum | 954 | 7,146.85 µm² |
| Packed right-shifting partial with 9-bit add/subtract | 865 | 6,314.81 µm² |

The mapping comparison uses Yosys 0.23/ABC with the same SKY130 HD TT
25 °C/1.8 V Liberty from OpenROAD-flow-scripts. It shows an 11.6% reduction
in mapped cell area for the full DSP. These estimates are from synthesis
before physical timing repairs, clock tree, taps and filler insertion.

## Build provenance

The selected target is the workshop's TTSKY26d flow, 1×2 SKY130A digital
tile. The Tiny Tapeout template uses a 161.00 × 225.76 µm die boundary
(36,347.36 µm²), with pins from `tt_block_1x2_pg.def` and met4 as the top
signal routing layer. Clock period is 100 ns. Local hardening uses LibreLane
3.0.14 and sky130A PDK revision `8afc8346a57fe1ab7934ba5a6056ea8b43078e71`.
Tiny Tapeout support tools are pinned to
`41dbb5143407738cf8d22445581dec659c030bdd`. GitHub Actions require a remote
repository and an authorized push. A separate confirmation applies to formal
tapeout submission.

- [SKY130 digital tile dimensions and templates](https://github.com/TinyTapeout/tt-support-tools/tree/41dbb5143407738cf8d22445581dec659c030bdd/tech/sky130A)
- [TTSKY26d GitHub Action](https://github.com/TinyTapeout/tt-gds-action/tree/ttsky26d)
- [Tiny Tapeout clock and board information](https://tinytapeout.com/specs/clock/)

### Reproduce the mapped area comparison

Run the following in each of the two source revisions, `3b0efc2` and
`3ed6e11`, with the same `LIB` file. Its SHA-256 was
`ec0e1067a35c8bf20b11e58d1e8ac53326067e4dac84a125cc1b917a3518d0d9`.

```sh
TOP=tt_um_yiminglu_tinydsp8
yosys -p "read_verilog src/project.v src/mul8_iter.v;
  hierarchy -check -top $TOP; synth -top $TOP -flatten -noabc;
  check -assert; dfflibmap -liberty $LIB; abc -liberty $LIB;
  clean; stat -liberty $LIB"
```

For hardening, check out the pinned support tools into `tt/`, install their
Python requirements, and use LibreLane 3.0.14 with its physical tools and PDK.
Run `./tt/tt_tool.py --create-user-config --pdk sky130A` and
`./tt/tt_tool.py --harden --no-docker --pdk sky130A` from this repository.
The official GDS workflow creates the same merged input and uses its
container-based toolchain.

## Physical implementation at 10 MHz

| Routing iteration | Worst-corner slew violations | Worst-corner fanout violations | Typical estimated power |
| --- | ---: | ---: | ---: |
| Workshop defaults at 100 ns | 219 | 1 | 82.72 µW |
| Post-global-route repair, 40% slew margin | 76 | 1 | 82.82 µW |
| Post-global-route repair, 65% slew margin | 0 | 1 | 82.79 µW |
| 65% slew margin plus 22 µm CTS buffer spacing | 0 | 0 | 89.87 µW |

In the first layout, the clock tree root drove 16 direct loads against a
fanout limit of 10. The 22 µm spacing changes the topology to two direct
loads at the root and closes max fanout without relaxing the limit. The
final configuration increases the typical power estimate by 8.6% versus the
first layout. The nominal clock network accounts for 44.42 µW of that final
89.87 µW total. Power comes from post-route parasitics and the timing
tool's default switching activity at 25 °C and 1.8 V. Workload-specific
and silicon power measurements remain open.

| Final result | Value |
| --- | ---: |
| Die boundary | 161.00 × 225.76 µm |
| Standard-cell area as reported by LibreLane | 10,682.70 µm² |
| Standard-cell utilization of core | 31.19% |
| Worst setup slack across analyzed corners | +53.079 ns |
| Worst hold slack across analyzed corners | +0.112 ns |
| Setup, hold, max transition, max fanout and max capacitance violations | 0 |
| Detailed routing DRC, Magic DRC, LVS errors and routing antenna violations | 0 |

Worst slack is the smallest slack across the reported corners. The timing
run used the macro's local constraints, including the flow's 20 ns input
and output delays. Full-chip mux timing, board behavior, and supply analysis
with actual top-level voltage source locations remain integration checks.
The macro has four unused input bits and 14 constant output bits across
the I/O data and output-enable buses. The flow warns about missing antenna
properties on ports with those counts. The router reports zero antenna
violations.

The final local GDS build reused the detailed-placement state of the second
iteration and reran from clock tree synthesis through layout, extraction,
static timing, and LVS. The committed flow configuration applies those same
clock tree and post-global-route repair parameters.

The final powered netlist passed all three functional gate-level suites with
the SKY130 simulation models and the workshop's functional delay settings.
Local Tiny Tapeout Precheck passed all 17 checks, including the tile boundary,
pin geometry, power ports, Magic DRC, and KLayout rule decks. Precheck used
the workflow's SKY130 PDK revision
`0536d02d875c8f67dd7cca3902ac457e62f20005`, with local Magic 8.3.623 and
KLayout 0.30.7. Actionlint and Tiny Tapeout's documentation check passed
locally. Remote GitHub Actions and formal submission are pending approval.

## Résumé

- Designed TinyDSP-8, a SKY130 Tiny Tapeout 1×2-tile fixed-point accelerator
  with a signed 8-bit iterative multiplier, 24-bit MAC, and programmable
  output scaling, ReLU, and saturation.
- Reduced mapped cell area by 11.6% using a reused 9-bit add/subtract
  datapath, verified all 65,536 signed input pairs in Cocotb, and closed
  routed timing at 10 MHz with clean DRC and LVS.
