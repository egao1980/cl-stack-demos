# Value records demo: a million notes, as records and flat

`harness-demos-value-records` is a tour of **value-protocol 0.3.1** from GHCR: immutable value records with structural equality, flat vectors of them, and constructors that refuse wrong values ([cl-stack#732](https://github.com/egao1980/cl-stack/issues/732), brief: [value-record.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/value-record.md)).

The model is a score: a `note` holds a `pitch` (letter, alter, octave), an onset and a duration. The pitch is shaped like music-theory's `spelled-pitch`, with a bounded octave so it can be stored flat.

Every result with a known answer is checked (36 checks), and the summary line reports the mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of one run.

## Run

```bash
cd harness/value-records
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-value-records")' \
  --eval '(harness-demos-value-records:run-demos)' > demo-output.txt 2>&1
```

No server and no network step after the packages are installed. A run takes about two seconds.

## What each section shows

1. **Records are values.** Two ways to build F#4 are `value=` and hash alike. There is no writer function. `with` returns an updated copy. `setf` on a nested field replaces the note held in the variable and leaves another holder of the old note alone. A record prints as `#S(…)` and reads back. A value table counts five pitches under two keys.
2. **Interning.** With `:intern t` equal records are `eq`, also after `with`, and work as keys of an `eql` hash table.
3. **Flat storage.** `pitch` and `note` are flat; `lyric` has a string field and falls back to a vector of records with the same API. A store by fields and two field writes change one element and leave its neighbours alone.
4. **A score of a million notes.** The same three passes over a `simple-vector` of `note` records and over a `note-vector`. Numbers from the committed run (SBCL 2.6.11, darwin/arm64):

   | | Vector of records | `note-vector` |
   |---|---|---|
   | Fill | 44 ms, 92.0 MB | 2 ms, 0 MB |
   | Every note an octave up and half a beat later | 33 ms, 92.0 MB | 1 ms, 0 MB |
   | Sum of MIDI numbers, 10 passes | 49 ms | 47 ms |
   | Full GC with the data live | 43 ms | 6 ms |

   Both end with the same notes and the same MIDI sum. Reads cost the same. Writes and the GC are where the flat vector wins.
5. **What still builds a record.** A field read written at the vector access allocates nothing. Passing the element to a function that reads the field builds the element first: 9.6 MB for 100,000 elements.
6. **Constructors refuse wrong values.** Records, interned records and a `define-checked-struct` structure signal `type-error` for an octave of 128 or a tempo of 0. ABCL and Miser store such a value from a plain `defstruct`.

## Issues found

- [music-theory#43](https://github.com/egao1980/music-theory/issues/43): on Miser, constructors accepted values outside the slot's type. Fixed in value-protocol 0.3.0 and 0.3.1; section 6 checks it.
- [value-protocol#8](https://github.com/egao1980/value-protocol/issues/8): with 0.2.1 the flat fill took 50 ms and 46 MB, slower than the vector of records, because `(note-vset v i (pitch …) …)` built each nested pitch first. A fused field write also skipped the field's type check. Both fixed in 0.2.2; section 4 checks that the fill allocates nothing.
- Section 5 is a known limit, not a bug: removing a record that only passes through a function call needs compiler work.
