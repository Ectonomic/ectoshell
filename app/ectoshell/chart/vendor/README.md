# Vega-Lite and Vega, for the Chart panel

The Chart panel draws charts from Vega-Lite descriptions. Vega-Lite needs Vega beside it. Both are the published
browser builds, unchanged, taken from the npm registry on November 16, 2026 (`npm pack`):

| File | Package | License | SHA-256 |
| --- | --- | --- | --- |
| `vega-lite.min.js` | vega-lite 6.5.0, `build/vega-lite.min.js` | BSD 3-Clause (`LICENSE-vega-lite`) | `83e215e84e308ee8688fa6503ba0f1cf8a3c05c0d61df2841a0b92bf86809e00` |
| `vega.min.js` | vega 6.4.0, `build/vega.min.js` | BSD 3-Clause (`LICENSE-vega`) | `8f6a3587cf8d4f42c7e08120e3eb05d067e746d554e39d2dcf52acc0bd5ba28f` |

Vega is the one package Vega-Lite requires.
Nothing else is taken: tooltips and the theme are Ectoshell's own (`../chart.html`).
