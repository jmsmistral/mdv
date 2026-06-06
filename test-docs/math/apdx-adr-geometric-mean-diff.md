## Geometric-mean ADR% (a “typical multiplicative day”)

Define the daily stretch factor:

$$
r_i=\frac{H_i}{L_i}
$$

### Arithmetic-mean ADR% (current script)

$$
\mathrm{ADR\%}_{\text{arith}}=\left(\frac{1}{N}\sum_{i=1}^{N} r_i - 1\right)\times 100
$$

### Geometric-mean ADR%

First compute the geometric mean of the factors:

$$
\mathrm{GM}(r)=\left(\prod_{i=1}^{N} r_i\right)^{\frac{1}{N}}
$$

Then convert that “typical factor” to a percent:

$$
\mathrm{ADR\%}_{\text{geo}}=\left(\mathrm{GM}(r)-1\right)\times 100
$$

Equivalent log form (often used for numerical stability):

$$
\mathrm{GM}(r)=\exp\left(\frac{1}{N}\sum_{i=1}^{N}\ln(r_i)\right)
$$

### Why you might use it

- Ratios like $$H/L$$ are **multiplicative** by nature.
- The geometric mean is typically **less sensitive to outlier days** (large spikes) than the arithmetic mean.
- It often better represents a “typical day” when ranges have a skewed distribution.

### Example (N = 3)

Suppose:

- $$r_1=1.05$$ (5%)
- $$r_2=1.05$$ (5%)
- $$r_3=1.20$$ (20% outlier)

**Arithmetic mean:**

$$
\bar r=\frac{1.05+1.05+1.20}{3}=1.10
$$

$$
\mathrm{ADR\%}_{\text{arith}}=(1.10-1)\times 100=10\%
$$

**Geometric mean:**

$$
\mathrm{GM}(r)=(1.05\times 1.05\times 1.20)^{\frac{1}{3}}
$$

$$
1.05\times 1.05\times 1.20 = 1.323
$$

$$
\mathrm{GM}(r)=1.323^{\frac{1}{3}}\approx 1.098
$$

$$
\mathrm{ADR\%}_{\text{geo}}=(1.098-1)\times 100\approx 9.8\%
$$

The geometric-mean ADR% is slightly lower here because it is pulled less by the outlier day, making it closer to a “typical” multiplicative stretch factor.
