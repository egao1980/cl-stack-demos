# image-icons demo: app.ico and app.icns from one picture

`harness-demos-image-icons` makes a Windows and a macOS application icon from one 1024 × 1024 logo, with **image-protocol 0.5.0** (several sizes in one `encode-image` call, `icon-images`) and **image-backend-lisp 0.2.0** (the ICO and ICNS codecs), both from GHCR. No native code. The logo is drawn in [`src/demo.lisp`](src/demo.lisp), so no outside asset is used.

```lisp
(img:encode-image (img:icon-images logo :ico) :ico)
(img:encode-image (img:icon-images logo :icns) :icns :retina t)
```

[`demo-output.txt`](demo-output.txt) is the output of the last run, on Windows x86-64 with SBCL 2.6.11. The two files land in `output/`, which git ignores.

## Run

```bash
cd harness/image-icons
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-image-icons")' \
  --eval '(harness-demos-image-icons:run-demos)'
```

## What each section shows

1. **`app.ico`.** The usual six sizes, 16 to 256, each resized from the logo and stored as PNG; read back, every pixel is equal. The order of the images does not change the file.
2. **`app.icns`.** Seven sizes, 16 to 1024. `:retina t` stores three of them (32, 256 and 512) a second time as the 2x version of the size half as large.
3. **Reading.** `probe-image` and `decode-image` give the largest image. Both formats are off until `:formats` or `*enabled-formats*` names them.
4. **Refusals.** 48 pixels in an ICNS, 1024 in an ICO, and an icon larger than its source.
5. **A restart.** An `is32` image (packed RGB, from before Mac OS X 10.5) signals `image-unsupported-feature`; `continue` leaves it out and the rest is read.

Whether Windows, macOS and Pillow read these files is tested in [image-backend-lisp](https://github.com/egao1980/image-backend-lisp), against `LoadImage`, `sips`, `iconutil` and Pillow.
