# Data report demo: DuckDB → Arrow → numpy/scipy → Lisp charts and PDF

`harness-demos-python-data-report` is a small data analysis pipeline written in Common Lisp, with Python doing only the numeric work. Real data goes into DuckDB. Lisp reads the results as Arrow columns that sit in DuckDB's own buffers. numpy sees those same buffers with no copy, scipy does the statistics and signal processing, and the numbers come back to Lisp. There, every scipy result that SQL can also compute is checked against DuckDB. Lisp then draws the charts as SVG and prints an A4 PDF report on headless Chrome.

The pieces: **python-backend-cffi 0.3.0** (CPython inside SBCL), **asdf-python 0.4.2** (the `.asd` makes a Python 3.14 venv with numpy, scipy and pooch), **cl-stack-duckdb 2.0.1.6** with `cl-stack-duckdb/arrow`, **arrow-protocol 0.5.1**, **buffer-protocol 0.2.0**, **canvas-backend-svg 0.1.0**, **html-protocol 0.1.3**, **browser-protocol 0.4.0** (`print-pdf`), **doc-extract-backend-pdf 0.3.0**, and **http-backend-async 0.5.2** on libuv for the download. Python has no matplotlib, pandas or pyarrow here.

```lisp
:components ((:python-requirements "python" :packages ("numpy" "scipy" "pooch")
                                   :python-version "3.14"
                                   :venv "harness-demos-python-data-report")
             (:cffi-python "python-cffi")
             ...)
```

52 results are checked. [`demo-output.txt`](demo-output.txt) is a run on macOS arm64 with SBCL 2.6.11, Python 3.14.10, numpy 2.5.5, scipy 1.18.1 and DuckDB 2.0.1, starting from an empty download cache. The report it printed is [`output/report.pdf`](output/report.pdf) (3 pages). Here is page 1:

![Page 1 of the report](output/report-page-1.png)

## Run

```bash
cd harness/python-data-report
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-python-data-report")' \
  --eval '(harness-demos-python-data-report:run-demos)' > demo-output.txt 2>&1
```

You need `uv` on `PATH`. asdf-python uses it to make the venv, and uv downloads Python 3.14 if it is missing. Chrome, Chromium or Edge is optional (`CHROME_PATH` picks one). With no browser, section 6 prints `SKIPPED:` and the other sections still run and pass. You also need a network connection the first time. The taxi file (50 MB) goes to `~/.cache/harness-demos/python-data-report/`, or to `HARNESS_DEMOS_DATA_CACHE`. Its SHA-256 is checked, and a cached copy that matches is not downloaded again. If the download fails, the taxi sections print `SKIPPED:`. scipy keeps the ECG in pooch's cache.

## The data

| Dataset | Size | Where it comes from | Licence |
|---|---|---|---|
| NYC TLC yellow taxi trips, January 2024 | 2,964,624 rows, Parquet, 50 MB | [TLC Trip Record Data](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page), downloaded at run time | NYC open data ([terms of use](https://www.nyc.gov/home/terms-of-use.page)), not committed |
| Palmer Penguins | 344 rows, CSV | [`fixtures/penguins.csv`](fixtures/penguins.csv), from [palmerpenguins](https://github.com/allisonhorst/palmerpenguins) | CC0 1.0, committed |
| ECG, MIT-BIH record 208 | 108,000 samples at 360 Hz | `scipy.datasets.electrocardiogram()` | [ODC-By 1.0](https://physionet.org/content/mitdb/1.0.0/) (PhysioNet), not committed |

Sources, hashes and credits are in [`fixtures/PROVENANCE.md`](fixtures/PROVENANCE.md).

## What each section shows

Everything is in [`src/`](src/): `support.lisp` (checks, the verified download), `data.lisp` (DuckDB, Arrow columns), `analysis.lisp` (the Python code), `report.lisp` (charts, HTML, PDF) and `demo.lisp` (the sections).

1. **Data in DuckDB.** The penguins CSV is loaded with `read_csv`, with `NA` read as NULL. The taxi Parquet file is downloaded with `http:get :want-stream t` on http-backend-async, written to the cache in pieces, and checked with crypto-protocol's SHA-256 hasher. DuckDB reads it with `read_parquet` (no httpfs extension) into a `trips` table of 2,869,620 trips: January pickups with 0 < distance < 100 mi and 0 < fare < $500. The ECG is loaded in Python.
2. **Arrow on the Lisp side.** `query-arrow ... :storage :foreign` returns 2,869,620 rows in 1,403 record batches, one per DuckDB data chunk of at most 2,048 rows. The section prints the schema and checks that every column buffer is `:foreign`, which means it is DuckDB's memory with no copy in Lisp. DuckDB also computes the aggregates used for the cross-check later: `count`, `avg`, `var_samp`, `regr_slope`, `regr_intercept`, `corr` and `stddev_pop`.
3. **Columns to numpy with no copy.** Each batch's buffer goes to numpy as a `py-memoryview`. For all 1,403 batches, numpy's `ctypes.data` is the address of the Arrow buffer, and the sum over the views equals DuckDB's `sum(distance)`. scipy needs each column as one array. The demo copies the batches into a `:static` buffer with one `memcpy` per batch, and numpy reads that buffer in place (same address again). Two other ways are timed for comparison: `arrow:combine-batches`, and `numpy.concatenate` over the views.
4. **scipy, checked against SQL.**
   - *Taxi:* `stats.describe`, `linregress`, `pearsonr`, `spearmanr` and `zscore` run over all 2.9M fares and distances. 9 results are compared with DuckDB's aggregates and agree to about 1e-14 relative, and the count of |z| > 4 outliers is the same as in SQL. A histogram with `gaussian_kde` is computed for trip distance. Hourly pickup counts come from a DuckDB `GROUP BY`; numpy reads the `int64` column in place, and its FFT finds the daily cycle.
   - *Penguins:* `f_oneway` and `kruskal` on body mass by species, plus `pearsonr` and `linregress` of mass on flipper length. Group counts, means and standard deviations are checked against `GROUP BY`, `corr` and `regr_slope`.
   - *ECG, the round trip:* the numpy array comes to Lisp through `py-buffer` with no copy (same address). It goes into DuckDB as an Arrow table with `append-arrow-table`, over the C Data Interface. A SQL window `avg(mv) OVER (ROWS BETWEEN CURRENT ROW AND 35 FOLLOWING)` comes back as Arrow and matches `numpy.convolve` to 1.8e-15. scipy then runs a Butterworth band-pass (`filtfilt`), `find_peaks` for the R peaks, and `welch` on Lisp's view of the array. The filtered signal comes back through `py-buffer`, again with no copy.
5. **Charts in Lisp.** canvas-backend-svg draws 8 SVG charts: penguin mass by species (bars), flipper against mass (scatter, one series per species), hourly trips with a 24 h moving average, the distance histogram with its KDE, fare against distance with the fit, the ECG raw and filtered, beat-to-beat heart rate, and the Welch spectrum on a log axis. `canvas:csp-violations` finds nothing in any of them.
6. **PDF report in Lisp.** An html-protocol document with `@page { size: A4 }`, the run information, a summary table, a findings paragraph written from the numbers, and the charts inline as SVG. browser-protocol `print-pdf :prefer-css-page-size t` prints it on headless Chrome to `output/report.pdf`. The demo checks the `%PDF-` header and the page count (`extract-metadata`: 3 pages), renders page 1 back to `output/report-page-1.png` at 110 dpi, and checks that the page is A4.
7. **Summary.** The checks and mismatches, plus the versions of Python, numpy, scipy, DuckDB and the Lisp libraries.

Numbers from the committed run:

| | |
|---|---|
| taxi file downloaded (http-backend-async, libuv, TLS) | 49,961,641 octets in 24.2 s |
| `read_parquet` into `trips` | 0.1 s |
| `query-arrow :storage :foreign`, 3 columns × 2,869,620 rows | 38.1 ms |
| same with `:storage :lisp` | 44.9 ms |
| 1,403 memoryviews handed to numpy, addresses compared | 1.2 ms |
| one column in one piece: `memcpy` per batch into `:static` (3 columns) | 13.0 ms |
| `arrow:combine-batches` (all 3 columns) | 36.1 ms |
| `numpy.concatenate` over the views (1 column) | 4.3 ms |
| `taxi_stats` (describe, linregress, pearsonr, spearmanr, zscore) | 0.6 s |
| fare = $6.36 + $3.684 × miles, r = 0.9448, Spearman rho 0.9295 | regr_slope / regr_intercept / corr agree to ~1e-14 |
| fares with \|z\| > 4 | 15,850 in both scipy and SQL |
| strongest periods of hourly trips (FFT) | 24.0 h, 12.0 h, 28.6 h |
| penguins: ANOVA F, Kruskal-Wallis H | 343.6 (p = 2.9e-82), 217.6 (p = 5.6e-48) |
| penguins: flipper vs mass r | 0.871 |
| ECG into DuckDB (`append-arrow-table`, 108,000 rows) | 2.8 ms |
| SQL moving average vs `numpy.convolve`, max difference | 1.8e-15 |
| ECG R peaks, beats a minute, median beat-to-beat rate | 500, 100.0, 105 bpm |
| 8 SVG charts | 271 ms |
| headless Chrome: launch, load, print | 1.0 s |
| checks | 52, 0 mismatches |

Record 208 has frequent premature ventricular beats. That is why the beat-to-beat rate ranges from 13 to 138 bpm, and why the ECG checks use the beat count rather than a resting-rate window.

## Issues found

- [arrow-protocol#27](https://github.com/egao1980/arrow-protocol/issues/27): `combine-batches` has no `:storage` key. It always builds a Lisp vector, and it copies foreign batches twice. The demo does its own `memcpy` per batch into a `:static` buffer instead (`gather-static` in `src/data.lisp`). That takes 13.0 ms where `combine-batches` takes 36.1 ms, and the buffer has a stable address for numpy.
- [canvas-protocol#24](https://github.com/egao1980/canvas-protocol/issues/24): a chart has a single mark kind, and line series always draw a circle at every point. The regression fit is therefore drawn as a dense scatter series, and the histogram as a stepped line series. The ECG and hourly charts show the per-point dots.
- Not a bug: `scipy.signal.filtfilt` returns an array with negative strides. `py-buffer` refuses it with `python-buffer-not-contiguous` (restart `copy-buffer`), so the Python code wraps the result in `np.ascontiguousarray`.
