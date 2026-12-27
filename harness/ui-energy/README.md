# A home and its energy, in a page and in a window at once

A house with solar panels, a battery, an electric car, and a power price that changes every hour. You see where the power goes hour by hour, say when the car must be full, and the program chooses the hours and says why. An assistant may suggest something better, and you decide.

The same home is shown twice at the same time: as a web page and in a native window. What you change in one shows in the other.

**The day is made up.** The sun, the use, the prices and the car are invented numbers. No real home, meter or tariff is behind them, and the assistant is a script: no language model, no network.

[Film, 36 s](ui-energy.mp4)

| Page, light | Page, dark |
|---|---|
| ![The page in light](page-light.png) | ![The page in dark](page-dark.png) |

| Tablet, light | Tablet, dark | Phone, light | Phone, dark |
|---|---|---|---|
| ![](tablet-light.png) | ![](tablet-dark.png) | ![](phone-light.png) | ![](phone-dark.png) |

The tablet and phone pictures are the native window, made tall enough to show all of what scrolls.

## Run

It needs Windows, SBCL and `cl-repo`. The packages are pinned in `cl-repo.lock`. The first run installs and compiles them, which took ten minutes on a busy PC, most of it for one file of ironclad. Later starts take about a minute.

```
pwsh harness/ui-energy/run.ps1            # the page in your browser and the window; close the window to end it
pwsh harness/ui-energy/run.ps1 demo       # writes demo-output.txt
pwsh harness/ui-energy/run.ps1 pictures   # writes the pictures above
pwsh harness/ui-energy/run.ps1 film       # writes ui-energy.mp4, needs ffmpeg
pwsh harness/ui-energy/run.ps1 measure    # how long the first window takes
pwsh harness/ui-energy/run.ps1 test       # all tests
```

Only the first one shows anything on the screen. The others use a headless Chrome or Edge and a window that is never shown.

## Start time and memory

Measured with `run.ps1 measure` (Windows 11, SBCL 2.6.11, everything compiled), two runs each:

| What | PC about 80 % busy | PC about 7 % busy |
|---|---|---|
| `cl-repo` starts and compares the packages with the lock ([cl-repository#638](https://github.com/egao1980/cl-repository/issues/638)) | 31 to 32 s | 25 to 27 s |
| SBCL starts and loads the program | about 20 s | not measured alone |
| the home with its plan | 0.01 s | 0.01 s |
| the window is open | 0.8 to 1.1 s | 0.5 to 0.6 s |
| its first picture | 1.0 to 1.3 s | 0.7 to 0.8 s |

The last three count from the end of loading. The program took at most 232 and 303 MB with the window alone, and 349 and 376 MB with the window and the page together. The headless browser is not in that: its processes add up to 557 MB, with shared memory counted more than once.

## One home, two runs

There is one process and one home. The hour, the deadline, the plan, the question of the assistant and its answer belong to the home (`model/home.lisp`), not to a view.

`ui-protocol` gives a run one backend. So there are two runs of one program, one for the page and one for the window. A run sends the home what a person does. The home tells every run its new state, each through `ui-send`. Nothing is polled, and no run reads another's state. One run with several backends would make this simpler: [ui-protocol#133](https://github.com/egao1980/ui-protocol/issues/133).

The question of the assistant has a number. The first answer to it counts, from whichever view, and ends it in both. The tests press "Use it" in both views at the same moment and see one change.

## The plan

The car needs a certain amount of energy between its arrival at 18:00 and the hour you name. Which hours are cheapest is a small linear problem: power from the grid costs the price of the hour, and power that the house would have sold costs only what the grid would have paid for it. When the battery may also buy, its charging and use are part of the same problem. It is solved through `optimize-protocol` with `optimize-backend-simplex`:

- it is written in Lisp, so there is no native library to install;
- it counts in exact fractions, so the costs add up to the cent;
- when a wish cannot be met, it says so, and the program answers in words with the earliest hour that is possible.

The cost of the plan stands beside the cost of charging at once. Both are the sum over the 24 hours of what is bought less what is sold.

## The assistant

It uses the public agent interface of `ui-protocol`: it finds the switch "The battery may also buy cheap power" in the tree and turns it on. The program does not change the plan for that. It makes a question of it, with what it would save. A policy (`policy-protocol`) lets the assistant touch only the two settings of the plan, the deadline and that switch, so it cannot answer its own question.

## The code

| Directory | What | Depends on |
|---|---|---|
| `model/` | the day, the plan, its words, the home; the clock is passed in | no UI |
| `picture/` | the picture of the flow, a function from an hour to a `canvas-protocol` draw list | no UI |
| `src/` | the program, its cards and charts, the assistant, the two views | `ui-protocol` and its backends |
| `film/` | a person's hand in both views; the demo, the pictures and the film | the above, a headless browser |
| `tests/` | energy in is energy out in every hour, limits hold, costs add up; no labels overlap; both views together | Rove |

## What is simplified, and what is missing

- One day of 24 hours. The battery (10 kWh, 3 kW) keeps 90 % of what it takes in. The car (54 kWh, 7.2 kW) keeps all of it.
- The sun, the use and the prices are known in advance and always come true, so the plan never has to be corrected.
- The battery follows a fixed rule (store what is left of the sun, use it when the house needs it) unless it may buy. Only then is it planned together with the car.
- The right edge of what scrolls in the window is under the scroll bar: [ui-backend-impeller#29](https://github.com/egao1980/ui-backend-impeller/issues/29).
- The text in the drawing asks for Segoe UI only, because the window does not take a list of fonts in order: [canvas-backend-impeller#8](https://github.com/egao1980/canvas-backend-impeller/issues/8).
- The window's legend shows an area and a line as the same square: [canvas-protocol#87](https://github.com/egao1980/canvas-protocol/issues/87).
- Charts are line charts, because the window does not draw every kind yet: [ui-backend-impeller#22](https://github.com/egao1980/ui-backend-impeller/issues/22).
- The text in the page's charts has another font than the page: [canvas-backend-svg#17](https://github.com/egao1980/canvas-backend-svg/issues/17). The page takes its theme from a global variable: [ui-backend-webview#46](https://github.com/egao1980/ui-backend-webview/issues/46).
- Tried on Windows 11 with SBCL 2.6.11 only.
