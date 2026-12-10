# Provenance

## `penguins.csv` (committed)

- Palmer Penguins: 344 penguins from three species near Palmer Station, Antarctica, 2007-2009.
- Source: https://raw.githubusercontent.com/allisonhorst/palmerpenguins/main/inst/extdata/penguins.csv (R package [palmerpenguins](https://github.com/allisonhorst/palmerpenguins), file as fetched on 2026-12-10, unchanged).
- SHA-256: `f204db2c753b0937caac3cb35258562c14f073e4bbc76be24b4c51ce22767a93`
- Licence: **CC0 1.0** (package `DESCRIPTION` and `LICENSE.md`).
- Credit: Horst AM, Hill AP, Gorman KB (2020). palmerpenguins: Palmer Archipelago (Antarctica) penguin data. doi:10.5281/zenodo.3960218. Data collected by Dr. Kristen Gorman and the Palmer Station LTER.

## NYC TLC yellow taxi trips, January 2024 (downloaded at run time, not committed)

- Source: https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_2024-01.parquet, listed on the [TLC Trip Record Data](https://www.nyc.gov/site/tlc/about/tlc-trip-record-data.page) page.
- 49,961,641 octets, 2,964,624 rows. SHA-256 `c4d59da7bbc8abaeeeb1727947ee93d9891a71acb42854bd80db1571b2030510` (the demo checks it).
- Terms: NYC Taxi & Limousine Commission open data, published for public use under the [NYC Open Data terms of use](https://www.nyc.gov/home/terms-of-use.page). The file is not redistributed here; the demo fetches it into `~/.cache/harness-demos/python-data-report/` (or `HARNESS_DEMOS_DATA_CACHE`).

## ECG (fetched by scipy at run time, not committed)

- `scipy.datasets.electrocardiogram()`: 5 minutes of MIT-BIH Arrhythmia Database record 208 (lead MLII, 19:35 to 24:35) at 360 Hz, 108,000 samples in mV. pooch downloads `ecg.dat` from https://github.com/scipy/dataset-ecg into its own cache.
- Licence: the MIT-BIH Arrhythmia Database on PhysioNet (https://physionet.org/content/mitdb/1.0.0/) is under the **Open Data Commons Attribution License v1.0**.
- Credit: Moody GB, Mark RG. The impact of the MIT-BIH Arrhythmia Database. IEEE Eng in Med and Biol 20(3):45-50 (2001), doi:10.13026/C2F305. Goldberger AL et al. PhysioBank, PhysioToolkit, and PhysioNet. Circulation 101(23):e215-e220 (2000).
