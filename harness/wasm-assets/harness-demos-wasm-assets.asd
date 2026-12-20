(asdf:defsystem "harness-demos-wasm-assets"
  :description "Bundle a Wasm module, compile WAT with wasm-protocol and fetch from a local mirror."
  :version "0.1.0"
  :defsystem-depends-on ("asdf-wasm")
  :depends-on ("asdf-wasm" "wasm-protocol" "wasm-backend-lisp" "crypto-protocol")
  :components ((:file "demo")))

(asdf:defsystem "harness-demos-wasm-assets/modules"
  :defsystem-depends-on ("asdf-wasm")
  :serial t
  :components ((:wasm-file "minutes")
               (:wasm-file "compiled" :source "minutes.wat")
               (:wasm-file "mirrored"
                :oci-blob "example.org/units@sha256:f726fc51adb8bcc99d363f165b8fe9016807b12dff6c1c325bb4143f9bb1c4a1")))
