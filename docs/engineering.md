# TinyDSP-8 engineering report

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
