# TinyDSP-8 dual-lane MAC and FIR trial

The trial reuses the original Tiny Tapeout pins, 1×2 SKY130A footprint and
100 ns clock constraint. Both signed 8-bit multipliers run in parallel and
share the 24-bit accumulator. The design combines two 16-bit signed products
in 17 bits. The FIR engine keeps three previous samples and four programmable
coefficients. It uses two passes and combines the pair sums in 18 bits.
See [register interface](info.md) for commands and an example.

| Post-route metric | Single-lane baseline | Dual MAC + FIR |
| --- | ---: | ---: |
| Standard-cell area | 10,682.70 µm² | 22,978.30 µm² |
| Core standard-cell utilization | 31.19% | 67.08% |
| Routed wire length | 24.88 mm | 56.95 mm |
| Worst setup slack | +53.079 ns | +55.338 ns |
| Worst hold slack | +0.112 ns | +0.100 ns |
| Typical estimated power | 89.87 µW | 188.78 µW |
| Detailed route DRC, Magic DRC, LVS errors and routing antenna violations | 0 | 0 |
| Max slew, max fanout and max capacitance violations | 0 | 0 |

Both use a 161.00 × 225.76 µm macro boundary. The power numbers use
post-route parasitics and the timing tool's default switching activity at
25 °C and 1.8 V. Measured power and per-mode workload estimates remain open.
The dual-lane typical estimate is about 2.10 times the baseline.

With operands preloaded and consecutive commands, the baseline issues one
multiply every 10 clocks. Pair mode issues two every 11 clocks, or 1.82×
the peak internal multiply rate. FIR commits 19 enabled clocks after
command acceptance. With one separate write per sample and no reads or stalls,
it accepts one sample per 21 clocks, about 476 ksample/s at 10 MHz. Host reads
and operand writes consume bus cycles. The trial retains the original
arithmetic right shift and saturation behavior.

The RTL regression includes 65,536 single-lane multiplication inputs,
two-lane signed edge cases, positive and negative overflow with both wrap and
saturation, FIR impulse response, maximum four-tap sum, random samples,
configuration, BUSY write interlocking, enable pauses and reset.

All five RTL suites and all five powered gate-level functional suites passed
locally. The 1×2 GDS passed all 17 local Tiny Tapeout Precheck checks.
This branch is based on the published viewer commit. The branch and physical
outputs are available in the trial package for review.
