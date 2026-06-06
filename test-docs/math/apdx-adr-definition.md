# ADR%

## *DEFINITION*

In this indicator, **ADR%** is computed as the *average intraday range* over the last **N** days, expressed as a percentage of the day’s **low**.

The key intuition:

- ADR% tells you typical “high-to-low expansion” over the last N days.
- When ADR% is higher, days have been making bigger swings (relative to their lows).
- When ADR% is lower, price action is tighter / less volatile (intraday).

Here's how it's calculted:

1) Per-day range (as a percent)

For a given day with High = \(H\) and Low = \(L\):

$$
\text{Daily Range \%}=\left(\frac{H}{L}-1\right)\times 100
$$

This is equivalent to:

$$
\text{Daily Range \%}=\left(\frac{H-L}{L}\right)\times 100
$$

**Intuition:** “From the day’s low, price stretched up by X% at the high.”


2) ADR% over N days (simple moving average)

The script computes:

$$
\mathrm{ADR\%}=\left(\mathrm{SMA}_N\left(\frac{H}{L}\right)-1\right)\times 100
$$

Where:

- $$\mathrm{SMA}_N(\cdot)$$ is the simple moving average over the last $$N$$ days.
- $$H$$ and $$L$$ are the day’s high and low.


3) Worked example (N = 3)

Assume these daily highs/lows:

| Day | Low (L) | High (H) | H/L | Daily Range % = (H/L − 1)×100 |
|---:|--------:|---------:|----:|------------------------------:|
| 1 | 100 | 105 | 1.0500 | 5.00% |
| 2 | 200 | 210 | 1.0500 | 5.00% |
| 3 | 50  | 55  | 1.1000 | 10.00% |

Average the ratios $$H/L$$:

$$
\mathrm{SMA}_3\left(\frac{H}{L}\right)=\frac{1.05+1.05+1.10}{3}=1.066666\ldots
$$

Convert to ADR%:

$$
\mathrm{ADR\%}=(1.066666\ldots-1**\times 100=6.6666\ldots\%\approx 6.67\%
$$

## *NOTES*

### 1) Note on averaging (why the script’s form is fine)

The script computes:

$$
\mathrm{ADR\%}=\left(\mathrm{SMA}_N\left(\frac{H}{L}\right)-1\right)\times 100
$$

You might wonder if that differs from “compute each day’s percent range, then average it”:

$$
\mathrm{ADR\%}=\mathrm{SMA}_N\left(\left(\frac{H}{L}-1\right)\times 100\right)
$$

For a **simple moving average**, these are **mathematically identical** because SMA is linear. Let

$$
r_i=\frac{H_i}{L_i}
$$

Then:

$$
\mathrm{SMA}_N\left((r_i-1)\times 100\right)
=100\left(\mathrm{SMA}_N(r_i)-1\right)
$$

So “average the ratio then convert to percent” gives the same result as “convert to percent then average,” as long as the averaging method is SMA.

*Intuition*

The ratio $$H/L$$ is a *multiplicative stretch factor* for the day (e.g., $$1.05$$ means a 5% stretch from low to high). The script averages these daily factors (arithmetic mean) and then converts the average factor into a percent by subtracting 1 and multiplying by 100.

*When it would differ*

If you used a **non-linear** summary (e.g., geometric mean, median, clamping outliers, or rounding daily values before averaging), then “average-then-convert” vs “convert-then-average” can produce different results.

See [ADR% geometric mean calculation difference](apdx-adr-geometric-mean-diff.md) for an example of the difference when calculating ADR% with the geometric mean versus the arithmetic mean, and where this would be used.
