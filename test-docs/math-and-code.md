# Math and Fenced Blocks

This fixture verifies that document math and fenced output/code can coexist in
the same render. The formulas must typeset, plain output must stay plain, known
languages must retain syntax highlighting, and TeX-looking text inside a fence
must remain literal.

## Display math before fences

The transformation calculates:

$$
\text{notional} = \text{price} \times \text{quantity}
$$

It then keeps only trades whose notional value is at least `1_000.0`.

```text
shape: (3, 5)
┌──────────┬────────┬────────┬──────────┬──────────┐
│ trade_id ┆ symbol ┆ price  ┆ quantity ┆ notional │
│ ---      ┆ ---    ┆ ---    ┆ ---      ┆ ---      │
│ i64      ┆ str    ┆ f64    ┆ i64      ┆ f64      │
╞══════════╪════════╪════════╪══════════╪══════════╡
│ 1        ┆ AAPL   ┆ 229.9  ┆ 10       ┆ 2299.0   │
│ 2        ┆ MSFT   ┆ 420.56 ┆ 5        ┆ 2102.8   │
│ 3        ┆ NVDA   ┆ 138.93 ┆ 20       ┆ 2778.6   │
└──────────┴────────┴────────┴──────────┴──────────┘
```

## Known-language code

```python
import polars as pl

result = (
    trades
    .with_columns(
        (pl.col("price") * pl.col("quantity")).alias("notional")
    )
    .filter(pl.col("notional") >= 1_000.0)
)
```

The selected row count is:

$$
n_{\text{selected}} = 3
$$

## Literal math-like content inside fences

None of the following fence contents should become MathJax:

```text
$not_math$
$$
\text{also not math}
$$
\[still literal\]
```

~~~unknown-language
An unknown language fence must not stop the rest of the document.
The literal price marker is $12.50 and this remains $not_math$.
~~~

Math after those fences must still render:

$$
\sum_{i=1}^{3} n_i = 3
$$
