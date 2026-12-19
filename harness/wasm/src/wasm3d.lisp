(in-package #:harness-demos-wasm)

;;; 15. WebAssembly 3.0 (wasm-protocol#4): GC (#35, wasm-backend-lisp#12) and
;;; canonical type identity (#45); then the whole frozen wg-3.0 spec set.

(defparameter *wasm3d-rec-group*
  "(rec
    (type $shape (sub (struct (field $tag i8))))
    (type $leaf (sub $shape (struct (field $tag i8) (field $val (mut i32)))))
    (type $node (sub final $shape (struct (field $tag i8) (field $kids (ref $kids)))))
    (type $kids (array (mut anyref))))"
  "A tree: $leaf and $node extend $shape (an i8 tag, packed); a node's kids are
an array of anyref: i31s, leaves and nodes.")

(defparameter *wasm3d-wat*
  (format nil "(module $gc
  ~a
  (global $tree (mut (ref null $node)) (ref.null $node))
  (global $alias (mut (ref null $node)) (ref.null $node))
  (func $leaf (param i32) (result (ref $leaf)) (struct.new $leaf (i32.const -2) (local.get 0)))
  ;; (1 (leaf 10) (node 5 (leaf 20)))
  (func $make (export \"make\") (result (ref $node))
    (struct.new $node (i32.const -3)
      (array.new_fixed $kids 3
        (ref.i31 (i32.const 1))
        (call $leaf (i32.const 10))
        (struct.new $node (i32.const -3)
          (array.new_fixed $kids 2 (ref.i31 (i32.const 5)) (call $leaf (i32.const 20)))))))
  ;; 1 i31, 2 leaf, 3 node, 0 anything else
  (func $kind (export \"kind\") (param anyref) (result i32)
    (block $node (result (ref $node))
      (block $leaf (result (ref $leaf))
        (block $i31 (result (ref i31))
          (local.get 0)
          (br_on_cast $i31 anyref (ref i31))
          (br_on_cast $leaf anyref (ref $leaf))
          (br_on_cast $node anyref (ref $node))
          (drop) (return (i32.const 0)))
        (drop) (return (i32.const 1)))
      (drop) (return (i32.const 2)))
    (drop) (i32.const 3))
  (func $sum (export \"sum\") (param anyref) (result i32)
    (local $kids (ref $kids)) (local $i i32) (local $acc i32)
    (block $node (result (ref $node))
      (block $leaf (result (ref $leaf))
        (block $i31 (result (ref i31))
          (local.get 0)
          (br_on_cast $i31 anyref (ref i31))
          (br_on_cast $leaf anyref (ref $leaf))
          (br_on_cast $node anyref (ref $node))
          (drop) (return (i32.const 0)))
        (return (i31.get_s)))
      (return (struct.get $leaf $val)))
    (local.set $kids (struct.get $node $kids))
    (block $done
      (loop $next
        (br_if $done (i32.ge_u (local.get $i) (array.len (local.get $kids))))
        (local.set $acc (i32.add (local.get $acc)
                          (call $sum (array.get $kids (local.get $kids) (local.get $i)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $next)))
    (local.get $acc))
  (func $tag (export \"tag\") (param anyref) (result i32)
    (struct.get_s $shape $tag (ref.cast (ref $shape) (local.get 0))))
  (func $val (export \"val\") (param anyref) (result i32)
    (struct.get $leaf $val (ref.cast (ref $leaf) (local.get 0))))
  (func $kid (export \"kid\") (param (ref $node) i32) (result anyref)
    (array.get $kids (struct.get $node $kids (local.get 0)) (local.get 1)))
  (func (export \"init\") (global.set $tree (call $make)))
  (func (export \"total\") (result i32) (call $sum (global.get $tree)))
  (func (export \"kind-at\") (param i32) (result i32)
    (call $kind (call $kid (ref.as_non_null (global.get $tree)) (local.get 0))))
  ;; the tree's first leaf set to 11
  (func (export \"bump\") (result i32)
    (struct.set $leaf $val (ref.cast (ref $leaf) (call $kid (ref.as_non_null (global.get $tree)) (i32.const 1)))
      (i32.const 11))
    (call $sum (global.get $tree)))
  (func (export \"alias\") (global.set $alias (global.get $tree))))" *wasm3d-rec-group*))

(defun wasm3d-user-wat (rec-group)
  "A second module with REC-GROUP: it imports a maker of $node by type and casts
what it makes."
  (format nil "(module $user
  ~a
  (type $maker (func (result (ref $node))))
  (import \"gc\" \"make\" (func $make (type $maker)))
  (func $second (export \"second\") (result i32)
    (struct.get $leaf $val
      (ref.cast (ref $leaf) (array.get $kids (struct.get $node $kids (call $make)) (i32.const 1))))))"
          rec-group))

(defun wasm3d-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "wasm3d.wasm"))

;;; GC references do not cross to wasmtime-py: the hosts call i32 exports only.
(defparameter *wasm3d-node-script*
  "const fs = require('fs');
WebAssembly.instantiate(fs.readFileSync(process.argv[1])).then(({instance}) => {
  const e = instance.exports, k = e['kind-at'];
  console.log(`node ${process.version}: total=${e.total()} kinds=${k(0)}${k(1)}${k(2)} bump=${e.bump()} total=${e.total()}`);
}).catch((error) => { console.error(String(error)); process.exit(1); });")

(defparameter *wasm3d-wasmtime-script*
  "import sys, importlib.metadata, wasmtime
config = wasmtime.Config()
for flag in ('wasm_gc', 'wasm_function_references', 'wasm_reference_types'):
    if hasattr(config, flag):
        setattr(config, flag, True)
engine = wasmtime.Engine(config)
store = wasmtime.Store(engine)
e = wasmtime.Instance(store, wasmtime.Module.from_file(engine, sys.argv[1]), []).exports(store)
f = lambda name, *args: e[name](store, *args)
kinds = ''.join(str(f('kind-at', n)) for n in range(3))
print(f\"wasmtime {importlib.metadata.version('wasmtime')}: total={f('total')} kinds={kinds}\"
      f\" bump={f('bump')} total={f('total')}\")")

(defun wasm3d-observation ()
  "What every runtime prints for the saved module: $tree came in built."
  "total=36 kinds=123 bump=37 total=37")

(defun wasm3d-line (instance)
  (flet ((call (name &rest args) (first (stack-wasm:invoke instance name args))))
    (let* ((total (call "total"))
           (kinds (format nil "~{~d~}" (loop for k below 3 collect (call "kind-at" k))))
           (bump (call "bump")))
      (format nil "total=~d kinds=~a bump=~d total=~d" total kinds bump (call "total")))))

(defun demo-wasm3d-runtimes (file)
  (let ((expected (wasm3d-observation))
        (node (find-program "node"))
        (uv (find-program "uv"))
        (wasm-tools (find-program "wasm-tools")))
    (if wasm-tools
        (check "wasm-tools validate exits 0" (run-tool (list wasm-tools "validate" "--features" "all" file)) 0)
        (format t "    wasm-tools not found: skipped~%"))
    (if node
        (multiple-value-bind (code out err) (run-tool (list node "-e" *wasm3d-node-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "node exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    node not found: skipped~%"))
    (if uv
        (multiple-value-bind (code out err)
            (run-tool (list uv "run" "--quiet" "--with" "wasmtime" "python" "-I" "-c" *wasm3d-wasmtime-script* file))
          (format t "    ~a~a~%" (last-line out) (last-line err))
          (check "wasmtime exits 0 and sees what Lisp sees"
                 (list code (subseq (last-line out) (1+ (or (position #\: (last-line out)) -1))))
                 (list 0 (concatenate 'string " " expected))))
        (format t "    uv not found: Wasmtime skipped~%"))))

(defun wasm3d-trap (thunk)
  "The condition type and text THUNK signals, or :returned."
  (handler-case (progn (funcall thunk) :returned)
    (error (c) (list (type-of c) (princ-to-string c)))))

(defun demo-wasm3d-lisp-view (i)
  "The tree as Lisp sees it, and a field set from Lisp that wasm then reads."
  (let* ((tree (first (stack-wasm:invoke i "make" nil)))
         (kids (stack-wasm:gc-struct-field tree 1))
         (leaf (stack-wasm:gc-array-element kids 1)))
    (check "make() returns a gc-struct" (typep tree 'stack-wasm:gc-struct) t)
    (check "gc-struct-type of it: a type-def" (stack-wasm:type-def-name (stack-wasm:gc-struct-type tree)) "node")
    (format t "    ~a~%" (one-line (stack-wasm:write-wat (stack-wasm:gc-struct-type leaf))))
    (check "gc-struct-field 0, the packed i8 tag -3, unsigned" (stack-wasm:gc-struct-field tree 0) 253)
    (check "tag(tree): struct.get_s gives it signed" (stack-wasm:invoke i "tag" (list tree)) '(-3))
    (check "gc-struct-field 1: the kids, a gc-array of 3"
           (list (stack-wasm:type-def-name (stack-wasm:gc-array-type kids)) (stack-wasm:gc-array-length kids))
           '("kids" 3))
    (check "gc-array-element 0: an i31" (stack-wasm:i31-value (stack-wasm:gc-array-element kids 0)) 1)
    (check "gc-array-element 1: a $leaf, field 1" (stack-wasm:gc-struct-field leaf 1) 10)
    (setf (stack-wasm:gc-struct-field leaf 1) 100)
    (check "(setf gc-struct-field) to 100: sum(tree) in wasm sees it" (stack-wasm:invoke i "sum" (list tree)) '(126))
    (check "(setf gc-struct-field) on the immutable tag"
           (wasm3d-trap (lambda () (setf (stack-wasm:gc-struct-field leaf 0) 7)))
           '(stack-wasm:wasm-access-error "immutable field"))
    tree))

(defun demo-wasm3d-identity (i)
  "A second module with the same rec group imports make by type and casts what
it makes; one that differs in a field does not link."
  (let* ((make (stack-wasm:instance-export i "make"))
         (imports `(("gc" . (("make" . ,make)))))
         (user-module (stack-wasm:read-wat (wasm3d-user-wat *wasm3d-rec-group*)))
         (ids (stack-wasm:module-type-identities user-module))
         (ids-gc (stack-wasm:module-type-identities (stack-wasm:read-wat *wasm3d-wat*)))
         (user (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine) user-module :imports imports)))
    (format t "~&~%  A second module, $user, with the same rec group, imports make:~%")
    (format t "    its $node: ~a~%" (aref ids 2))
    (check "$user's $node and $gc's $node are one canonical-type (EQ)" (eq (aref ids 2) (aref ids-gc 2)) t)
    (check "value-type-identity of make()'s result is it"
           (eq (stack-wasm:value-type-identity (first (stack-wasm:invoke i "make" nil))) (aref ids 2)) t)
    (check "canonical-subtype-p $node $shape, depth of $node"
           (list (stack-wasm:canonical-subtype-p (aref ids 2) (aref ids 0)) (stack-wasm:canonical-type-depth (aref ids 2)))
           '(t 1))
    (check "second(): $user casts $gc's kid 1 to its own $leaf" (stack-wasm:invoke user "second" nil) '(10))
    (let ((other (uiop:frob-substrings (wasm3d-user-wat *wasm3d-rec-group*) '("(field $tag i8)")
                                       (lambda (match emit) (declare (ignore match)) (funcall emit "(field $tag i16)")))))
      (check "the same with an i16 tag: another type, the import does not link"
             (wasm3d-trap (lambda () (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                                             (stack-wasm:read-wat other) :imports imports)))
             '(stack-wasm:wasm-link-error "incompatible import type: \"gc\" \"make\"")))))

(defun demo-wasm3d-snapshot (i)
  (format t "~&~%  The tree in the mutable global $tree, saved with snapshot-instance:~%")
  (stack-wasm:invoke i "init" nil)
  (let ((snapshot (stack-wasm:snapshot-instance i)))
    (format t "    ~a~%" (one-line (stack-wasm:write-wat (find-if (lambda (f) (typep f 'stack-wasm:global))
                                                                  (stack-wasm:module-fields snapshot)))))
    (stack-wasm:write-wasm snapshot :stream (wasm3d-file))
    (format t "~&  saved: ~a~%" (file-namestring (wasm3d-file)))
    (let ((again (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine)
                                         (stack-wasm:read-wasm (wasm3d-file)))))
      (check "loaded back in Lisp, $tree kept" (wasm3d-line again) (wasm3d-observation))))
  (demo-wasm3d-runtimes (uiop:native-namestring (wasm3d-file)))
  (format t "~&~%  alias(): the same tree in $alias too. A constant expression cannot share it:~%")
  (stack-wasm:invoke i "alias" nil)
  (let* ((seen '())
         (snapshot (handler-bind ((stack-wasm:wasm-snapshot-value-error
                                    (lambda (c)
                                      (format t "    ~a, taken: use-null~%" c)
                                      (push (eq (stack-wasm:wasm-snapshot-value-error-extern c)
                                                (stack-wasm:instance-extern i :global 1))
                                            seen)
                                      (stack-wasm:use-null c))))
                     (stack-wasm:snapshot-instance i))))
    (check "wasm-snapshot-value-error for $alias" seen '(t))
    (format t "    ~a~%" (one-line (stack-wasm:write-wat (second (remove-if-not (lambda (f) (typep f 'stack-wasm:global))
                                                                                (stack-wasm:module-fields snapshot))))))))

(defun demo-wasm3-spec ()
  (format t "~&~%  The frozen wg-3.0 spec files on the interpreter:~%")
  (let ((files (wasm-protocol/conformance:spec-fixture-files :suite :wg-3.0))
        (failures 0) (passed 0) (total 0))
    (dolist (file files)
      (let ((report (wasm-protocol/conformance:run-wast file (make-instance 'wasm-backend-lisp:lisp-engine))))
        (incf failures (length (wasm-protocol/conformance:wast-report-failures report)))
        (dolist (kind (wasm-protocol/conformance:wast-report-kinds report))
          (incf passed (wasm-protocol/conformance:wast-report-passed report kind))
          (incf total (wasm-protocol/conformance:wast-report-total report kind)))))
    (format t "    ~d files, ~d of them simd/ or relaxed-simd/, ~d gc/; commands passed ~d of ~d~%"
            (length files)
            (count-if (lambda (f) (search "simd" (namestring f))) files)
            (count-if (lambda (f) (search "/gc/" (namestring f))) files)
            passed total)
    (check "wg-3.0 files run, failures" (list (length files) failures) (list 175 0))))

(defun demo-wasm3d ()
  (section "15. WebAssembly 3.0: GC")
  (let ((module (stack-wasm:read-wat *wasm3d-wat*)))
    (check "validates" (progn (stack-wasm:validate-module module) t) t)
    (let ((i (stack-wasm:instantiate (make-instance 'wasm-backend-lisp:lisp-engine) module)))
      (let ((tree (first (stack-wasm:invoke i "make" nil))))
        (check "sum(make()): wasm builds (1 (leaf 10) (node 5 (leaf 20))) and sums it"
               (stack-wasm:invoke i "sum" (list tree)) '(36))
        (check "kind of each kid by br_on_cast: i31, $leaf, $node"
               (loop for k below 3 collect (first (stack-wasm:invoke i "kind" (list (first (stack-wasm:invoke i "kid" (list tree k)))))))
               '(1 2 3))
        (check "kind of the kids array (from Lisp): no cast matches"
               (stack-wasm:invoke i "kind" (list (stack-wasm:gc-struct-field tree 1))) '(0))
        (check "val(tree): ref.cast to $leaf"
               (wasm3d-trap (lambda () (stack-wasm:invoke i "val" (list tree))))
               '(stack-wasm:wasm-cast-failure "cast failure: func 5 $val, ref.cast (body 1)"))
        (check "kid(tree, 3): array.get past the end"
               (wasm3d-trap (lambda () (stack-wasm:invoke i "kid" (list tree 3))))
               '(stack-wasm:wasm-array-out-of-bounds "out of bounds array access: func 6 $kid, array.get (body 3)")))
      (format t "~&~%  The values as Lisp sees them:~%")
      (demo-wasm3d-lisp-view i)
      (demo-wasm3d-identity i)
      (demo-wasm3d-snapshot i)))
  (demo-wasm3-spec))
