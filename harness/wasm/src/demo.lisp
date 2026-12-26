(in-package #:harness-demos-wasm)

(defvar *mismatches* 0)

(defun section (title)
  (format t "~&~%== ~a~%" title))

(defun check (label got expect)
  "Print LABEL and GOT; a GOT not EQUALP to EXPECT counts as a mismatch."
  (format t "~&  ~a: ~s~%" label got)
  (unless (equalp got expect)
    (incf *mismatches*)
    (format t "    !! expected ~s~%" expect)))

(defun indented (text)
  "Print TEXT with every line indented by four spaces."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil)
          while line
          do (format t "    ~a~%" line))))

(defun idx-text (idx)
  (format nil "~d ($~a)" (stack-wasm:idx-value idx) (stack-wasm:idx-name idx)))

(defun comment-text (c)
  (format nil "~(~a~) ~s" (stack-wasm:comment-kind c) (stack-wasm:comment-text c)))

(defparameter *module-source*
  "(module $demo
  ;;@think a tiny module: two functions, memory with a greeting, two constants
  (memory $mem (export \"mem\") 1)
  (data (i32.const 16) \"h\\u{e9}llo \\u{1F600}\\00\\ff\")
  ;; adds two numbers
  (func $add (export \"add\") (param $a i32) (param $b i32) (result i32)
    (i32.add (local.get $a) (local.get $b)))
  (func $fac (export \"fac\") (param $n i64) (result i64)
    (if (result i64) (i64.eqz (local.get $n))
      (then (i64.const 1))
      (else (i64.mul (local.get $n) (call $fac (i64.sub (local.get $n) (i64.const 1)))))))
  (global $tau f64 (f64.const 0x1.921fb54442d18p+2))
  (global $quiet f32 (f32.const nan:0x200000)) (; a NaN with a payload ;))")

(defun demo-module ()
  (section "1. A module read, looked at, printed and read back")
  (format t "~&  Source:~%")
  (indented *module-source*)
  (let* ((m (stack-wasm:read-wat *module-source*))
         (memory (first (stack-wasm:module-memories m)))
         (add (first (stack-wasm:module-funcs m)))
         (fac (second (stack-wasm:module-funcs m)))
         (data (first (stack-wasm:module-datas m)))
         (if-instr (find :if (stack-wasm:func-body fac) :key #'stack-wasm:instruction-op))
         (call (find :call (stack-wasm:instruction-else if-instr)
                     :key #'stack-wasm:instruction-op)))
    (format t "~&~%  Model:~%")
    (check "module name" (stack-wasm:module-name m) "demo")
    (check "fields, inline exports expanded in place"
           (mapcar (lambda (f) (string-downcase (type-of f))) (stack-wasm:module-fields m))
           '("memory" "wasm-export" "data-segment" "func" "wasm-export" "func"
             "wasm-export" "global" "global"))
    (check "exports (name kind index)"
           (mapcar (lambda (e)
                     (list (stack-wasm:export-name e) (stack-wasm:export-kind e)
                           (idx-text (stack-wasm:export-index e))))
                   (stack-wasm:module-exports m))
           '(("mem" :memory "0 ($mem)") ("add" :func "0 ($add)") ("fac" :func "1 ($fac)")))
    (check "comment before the memory" (mapcar #'comment-text (stack-wasm:node-comments memory))
           '("line \"@think a tiny module: two functions, memory with a greeting, two constants\""))
    (check "comment before $add" (mapcar #'comment-text (stack-wasm:node-comments add))
           '("line \" adds two numbers\""))
    (check "module trailing comment" (mapcar #'comment-text (stack-wasm:node-trailing-comments m))
           '("block \" a NaN with a payload \""))
    (check "$add params"
           (mapcar (lambda (p) (list (car p) (stack-wasm:num-type-kind (cdr p))))
                   (stack-wasm:type-use-params (stack-wasm:func-type-use add)))
           '(("a" :i32) ("b" :i32)))
    (check "$add body, unfolded (op and index beside its name)"
           (mapcar (lambda (i)
                     (cons (stack-wasm:instruction-op i)
                           (mapcar #'idx-text (stack-wasm:instruction-args i))))
                   (stack-wasm:func-body add))
           '((:local.get "0 ($a)") (:local.get "1 ($b)") (:i32.add)))
    (check "$fac recursion: call in the else branch"
           (idx-text (first (stack-wasm:instruction-args call))) "1 ($fac)")
    (check "data octets (\\u{e9}, \\u{1F600} as UTF-8, then \\00 \\ff)"
           (coerce (stack-wasm:data-bytes data) 'list)
           '(104 195 169 108 108 111 32 240 159 152 128 0 255))
    (check "data offset" (mapcar #'stack-wasm:instruction-args (stack-wasm:data-offset data))
           '((16)))
    (check "float constants as bit patterns"
           (mapcar (lambda (g)
                     (list (stack-wasm:global-name g)
                           (stack-wasm:num-type-kind (stack-wasm:global-val-type g))
                           (format nil "#x~x" (first (stack-wasm:instruction-args
                                                      (first (stack-wasm:global-init g)))))))
                   (stack-wasm:module-globals m))
           '(("tau" :f64 "#x401921FB54442D18") ("quiet" :f32 "#x7FA00000")))
    (let ((folded (stack-wasm:write-wat m))
          (flat (stack-wasm:write-wat m :style :flat)))
      (format t "~&~%  (write-wat m) ; :folded~%")
      (indented folded)
      (format t "~&  (write-wat m :style :flat)~%")
      (indented flat)
      (check "(wasm-equal m (read-wat folded))"
             (stack-wasm:wasm-equal m (stack-wasm:read-wat folded)) t)
      (check "(wasm-equal m (read-wat flat))"
             (stack-wasm:wasm-equal m (stack-wasm:read-wat flat)) t))
    m))

(defun demo-input (m)
  (section "2. REPL input against the module (read-wat-input)")
  (flet ((input (text expect-kind)
           (multiple-value-bind (object kind) (stack-wasm:read-wat-input text :module m)
             (format t "~&  ~s~%" text)
             (check "  kind" kind expect-kind)
             (format t "    :flat~%")
             (indented (stack-wasm:write-wat object :style :flat))
             object)))
    (let ((fields (input "(func $double (param $x i32) (result i32) (call $add (local.get $x) (local.get $x)))"
                         :fields)))
      (check "  $add resolved against the module"
             (idx-text (first (stack-wasm:instruction-args
                               (third (stack-wasm:func-body (first fields))))))
             "0 ($add)"))
    (let ((instrs (input "i32.const 2 i32.const 3 call $add" :instructions)))
      (check "  ops" (mapcar #'stack-wasm:instruction-op instrs) '(:i32.const :i32.const :call)))
    (input "(call $fac (i64.const 5))" :instructions)))

(defparameter *script*
  "(module $m (func (export \"add\") (param i32 i32) (result i32) (i32.add (local.get 0) (local.get 1))))
(assert_return (invoke \"add\" (i32.const 1) (i32.const 2)) (i32.const 3))
(assert_return (invoke $m \"add\" (i32.const 0xffffffff) (i32.const 1)) (i32.const 0))
(assert_malformed (module quote \"(func (i32.const 0x))\") \"unknown operator\")
(register \"lib\" $m)")

(defun demo-wast ()
  (section "3. A .wast script (read-wast)")
  (indented *script*)
  (let ((commands (stack-wasm:read-wast *script*)))
    (dolist (c commands)
      (let ((a (stack-wasm:wast-command-action c))
            (source (stack-wasm:wast-command-module-source c)))
        (format t "~&  line ~d ~(~a~)~@[ [~(~a~)]~]~@[ $~a~]~@[ ~a~]~@[ expect ~s~]~@[ quote ~s~]~@[ message ~s~]~@[ as ~s~]~%"
                (stack-wasm:wast-command-line c)
                (stack-wasm:wast-command-kind c)
                (stack-wasm:wast-command-module-form c)
                (unless a (stack-wasm:wast-command-module-name c))
                (when a
                  (format nil "(~(~a~)~@[ $~a~] ~s~{ ~s~})"
                          (stack-wasm:wast-action-kind a) (stack-wasm:wast-action-module a)
                          (stack-wasm:wast-action-name a)
                          (mapcar #'stack-wasm:instruction-args (stack-wasm:wast-action-args a))))
                (mapcar #'stack-wasm:instruction-args (stack-wasm:wast-command-expected c))
                (when source (map 'string #'code-char source))
                (stack-wasm:wast-command-message c)
                (stack-wasm:wast-command-name c))))
    (check "kinds" (mapcar #'stack-wasm:wast-command-kind commands)
           '(:module :assert-return :assert-return :assert-malformed :register))
    (check "0xffffffff reads as signed"
           (stack-wasm:instruction-args
            (first (stack-wasm:wast-action-args (stack-wasm:wast-command-action (third commands)))))
           '(-1))))

(defun restart-names (c)
  (remove-duplicates (mapcar #'restart-name (compute-restarts c)) :from-end t))

(defun demo-errors ()
  (section "4. Errors and restarts")
  (let ((text "(module
  (func $f (result i32)
    (i32.const 1))
  (func $g (result i32) i32.const \"x\"))"))
    (format t "~&  Malformed text:~%")
    (indented text)
    (handler-case (stack-wasm:read-wat text)
      (stack-wasm:wat-syntax-error (c)
        (format t "    => ~(~a~): ~a~%" (type-of c) c)
        (check "line, column" (list (stack-wasm:wat-syntax-error-line c)
                                    (stack-wasm:wat-syntax-error-column c))
               '(4 35)))))
  (let ((text "(module
  (func $one (result i32) (i32.const 1))
  (func $bad (result i32) (i32.frobnicate))
  (func $two (result i32) (i32.const 2)))")
        (taken nil))
    (format t "~&~%  A module with one bad field:~%")
    (indented text)
    (let ((m (handler-bind ((stack-wasm:wat-syntax-error
                              (lambda (c)
                                (format t "    signalled ~(~a~): ~a~%" (type-of c) c)
                                (format t "    restarts: ~{~(~a~)~^ ~}~%" (restart-names c))
                                (format t "    taken: skip-field~%")
                                (setf taken t)
                                (invoke-restart 'stack-wasm:skip-field))))
               (stack-wasm:read-wat text))))
      (check "skip-field taken" taken t)
      (check "functions left" (mapcar #'stack-wasm:func-name (stack-wasm:module-funcs m))
             '("one" "two"))))
  (let ((text "(module
  (func $add (param i32 i32) (result i32) (i32.add (local.get 0) (local.get 1)))
  (func $main (result i32) (call $ad (i32.const 2) (i32.const 3))))"))
    (format t "~&~%  A typo in an identifier ($ad for $add):~%")
    (indented text)
    (let* ((m (handler-bind ((stack-wasm:wat-unknown-identifier
                               (lambda (c)
                                 (format t "    signalled ~(~a~): ~a~%" (type-of c) c)
                                 (format t "    name ~s, space ~s, restarts: ~{~(~a~)~^ ~}~%"
                                         (stack-wasm:wat-unknown-identifier-name c)
                                         (stack-wasm:wat-unknown-identifier-space c)
                                         (restart-names c))
                                 (format t "    taken: (use-value 0)~%")
                                 (use-value 0 c))))
                (stack-wasm:read-wat text)))
           (main (second (stack-wasm:module-funcs m)))
           (call (car (last (stack-wasm:func-body main)))))
      (check "the call now" (idx-text (first (stack-wasm:instruction-args call))) "0 ($add)")
      (format t "~&  use-value takes the target's name (wasm-protocol#8, fixed in 0.3.2), so the printed module reads back:~%")
      (format t "    ~a~%"
              (handler-case (progn (stack-wasm:read-wat (stack-wasm:write-wat m)) "read back")
                (stack-wasm:wat-syntax-error (c) (princ-to-string c)))))))

(defun hex-head (octets n)
  (format nil "~{~2,'0x~^ ~}~:[~; ...~]" (coerce (subseq octets 0 (min n (length octets))) 'list)
          (> (length octets) n)))

(defun wasm-file ()
  (asdf:system-relative-pathname "harness-demos-wasm" "demo.wasm"))

(defun demo-binary ()
  (section "5. Save as .wasm and load back")
  (let* ((m (stack-wasm:read-wat *module-source*))
         (octets (stack-wasm:write-wasm m))
         (bare (stack-wasm:write-wasm m :names nil :comments nil)))
    (format t "~&  write-wasm: ~d octets: ~a~%" (length octets) (hex-head octets 16))
    (check "magic and version" (coerce (subseq octets 0 8) 'list) '(0 97 115 109 1 0 0 0))
    (check "custom sections in the file"
           (mapcar #'stack-wasm:custom-name
                   (stack-wasm:module-customs (stack-wasm:read-wasm octets :names nil :comments nil)))
           '("name" "cl-stack.comments"))
    (format t "~&  without names and comments: ~d octets~%" (length bare))
    (stack-wasm:write-wasm m :stream (wasm-file))
    (format t "~&  saved to ~a~%" (file-namestring (wasm-file)))
    (let* ((back (stack-wasm:read-wasm (wasm-file)))
           (add (first (stack-wasm:module-funcs back)))
           (fac (second (stack-wasm:module-funcs back))))
      (check "read back equals module-binary-form"
             (stack-wasm:wasm-equal back (stack-wasm:module-binary-form m)) t)
      (check "names back" (list (stack-wasm:module-name back) (stack-wasm:func-name add)
                                (stack-wasm:func-name fac)
                                (mapcar #'car (stack-wasm:type-use-params (stack-wasm:func-type-use add))))
             '("demo" "add" "fac" ("a" "b")))
      (check "comments back"
             (list (mapcar #'comment-text (stack-wasm:node-comments (first (stack-wasm:module-memories back))))
                   (mapcar #'comment-text (stack-wasm:node-comments add)))
             '(("line \"@think a tiny module: two functions, memory with a greeting, two constants\"")
               ("line \" adds two numbers\"")))
      (check "call in $fac still names $fac"
             (idx-text (first (stack-wasm:instruction-args
                               (find :call (stack-wasm:instruction-else
                                            (find :if (stack-wasm:func-body fac)
                                                  :key #'stack-wasm:instruction-op))
                                     :key #'stack-wasm:instruction-op))))
             "1 ($fac)")
      (format t "~&  Loaded module printed (types the binary needs are now explicit):~%")
      (indented (stack-wasm:write-wat back)))
    (let ((plain (stack-wasm:read-wasm bare)))
      (check "a bare file has no names" (stack-wasm:func-name (first (stack-wasm:module-funcs plain))) nil)))
  (format t "~&~%  Truncated file:~%")
  (let ((cut (subseq (stack-wasm:write-wasm (stack-wasm:read-wat *module-source*)) 0 40)))
    (handler-case (stack-wasm:read-wasm cut)
      (stack-wasm:wasm-binary-error (c)
        (format t "    => ~(~a~): ~a~%" (type-of c) c)
        (check "offset within the input" (<= 0 (stack-wasm:wasm-binary-error-offset c) 40) t))))
  (format t "~&~%  A damaged comments section:~%")
  (let* ((m (stack-wasm:read-wat "(module (func $f) (@custom \"cl-stack.comments\" \"\\ff\\ff\"))"))
         (taken nil)
         (back (handler-bind ((stack-wasm:wasm-custom-section-error
                                (lambda (c)
                                  (format t "    signalled ~(~a~): ~a~%" (type-of c) c)
                                  (format t "    restarts: ~{~(~a~)~^ ~}~%" (restart-names c))
                                  (format t "    taken: skip-section~%")
                                  (setf taken t)
                                  (stack-wasm:skip-section c))))
                 (stack-wasm:read-wasm (stack-wasm:write-wasm m)))))
    (check "skip-section taken" taken t)
    (check "kept as an opaque custom section"
           (mapcar #'stack-wasm:custom-name (stack-wasm:module-customs back))
           '("cl-stack.comments"))
    (check "name of $f still read" (stack-wasm:func-name (first (stack-wasm:module-funcs back))) "f")))

(defun type-name (type)
  "TYPE (a val-type) as its WAT name."
  (if (typep type 'stack-wasm:num-type)
      (string-downcase (stack-wasm:num-type-kind type))
      (format nil "~(~a~)ref" (stack-wasm:ref-type-heap-type type))))

(defun type-names (types)
  (mapcar #'type-name types))

(defun typed (text m)
  "Type the bare instructions TEXT against M, REPL-style: (results params polymorphic),
types as WAT names."
  (multiple-value-bind (results params polymorphic)
      (stack-wasm:type-instructions (stack-wasm:read-wat-input text :module m) :module m)
    (list (type-names results) (type-names params) polymorphic)))

(defun check-typed (what text m expect)
  (format t "~&  ~a~%    ~a~%" what text)
  (check "  results, params, polymorphic" (typed text m) expect))

(defun validation-text (thunk)
  "Call THUNK; the wasm-validation-error it signals as text, or :valid."
  (handler-case (progn (funcall thunk) :valid)
    (stack-wasm:wasm-validation-error (c) (princ-to-string c))))

(defparameter *session-source*
  "(module $session
  (func $add (param i32 i32) (result i32) (i32.add (local.get 0) (local.get 1)))
  (func $double (param $x i32) (result i32) (call $add (local.get $x) (local.get $x))))")

(defparameter *invalid-source*
  "(module
  (func $one (result i32) (i32.const 1))
  (func $bad (result i32) (i32.add (i32.const 1) (f32.const 2)))
  (func $two (result i64) (call $one))
  (global $g i32 (i64.const 0))
  (export \"one\" (func $one))
  (export \"one\" (func $two)))")

(defun demo-validate (m)
  (section "6. Validate")
  (check "(validate-module m) returns m" (eq m (stack-wasm:validate-module m)) t)
  (format t "~&~%  Bare expressions typed against the module (type-instructions), as a REPL would:~%")
  (check-typed "constants, a module call and a global"
               "(call $add (i32.const 1) (i32.const 2)) (global.get $tau)" m '(("i32" "f64") () nil))
  (check-typed "operands missing from the stack become params, deepest first"
               "i64.eqz i32.add" m '(("i32") ("i32" "i64") nil))
  (check-typed "a call with its argument still to come" "call $fac" m '(("i64") ("i64") nil))
  (check-typed "after unreachable the stack is polymorphic"
               "(i32.const 1) unreachable i32.add" m '(("i32") () t))
  (format t "~&~%  A sequence that does not type:~%")
  (check "(i32.add (i32.const 1) (i64.const 2))"
         (validation-text
          (lambda () (typed "(i32.add (i32.const 1) (i64.const 2))" m)))
         "instructions: i32.add (instructions 2): type mismatch: expected [i32 i32], got [i32 i64] (line 1, column 1)")
  (format t "~&~%  A new function checked against the module (validate-fields):~%")
  (let ((fields (stack-wasm:read-wat-input
                 "(func $square (export \"square\") (param $x i64) (result i64) (i64.mul (local.get $x) (local.get $x)))"
                 :module m)))
    (check "fields read (an inline export is a second field)"
           (mapcar (lambda (f) (string-downcase (type-of f))) fields) '("func" "wasm-export"))
    (check "validate-fields returns them" (eq fields (stack-wasm:validate-fields fields m)) t))
  (check "a new function whose body does not fit"
         (validation-text
          (lambda ()
            (stack-wasm:validate-fields
             (stack-wasm:read-wat-input "(func $half (param f64) (result i32) (f64.div (local.get 0) (f64.const 2)))"
                                        :module m)
             m)))
         "func 2 $half (body 3): type mismatch: expected [i32], got [f64] (line 1, column 1)")
  (format t "~&~%  Redefining a function with another type. The session module:~%")
  (indented *session-source*)
  (let* ((s (stack-wasm:validate-module (stack-wasm:read-wat *session-source*)))
         (old (first (stack-wasm:module-funcs s)))
         (text "(func $add (param i64 i64) (result i64) (i64.add (local.get 0) (local.get 1)))"))
    (format t "~&  Read against the module with :redefine t, the new $add takes the old one's place:~%    ~a~%" text)
    (multiple-value-bind (fields kind replaces) (stack-wasm:read-wat-input text :module s :redefine t)
      (check "kind, and the (new . old) pairs for :replaces"
             (list kind (length replaces) (eq (car (first replaces)) (first fields))
                   (eq (cdr (first replaces)) old))
             '(:fields 1 t t))
      (let ((c (handler-case (progn (stack-wasm:validate-fields fields s :replaces replaces) nil)
                 (stack-wasm:wasm-validation-error (c) c))))
        (format t "    => ~(~a~): ~a~%" (type-of c) c)
        (check "the error names the caller"
               (and c (list (princ-to-string c)
                            (eq (stack-wasm:wasm-validation-error-field c) (second (stack-wasm:module-funcs s)))
                            (stack-wasm:wasm-validation-error-path c)
                            (type-names (stack-wasm:wasm-validation-error-expected c))
                            (type-names (stack-wasm:wasm-validation-error-actual c))))
               '("func 1 $double: call (body 2): type mismatch: expected [i64 i64], got [i32 i32] (line 3, column 45)"
                 t (:body 2) ("i64" "i64") ("i32" "i32")))))
    (check "same type, a body that calls the module's $double: only the new body is checked"
           (validation-text
            (lambda ()
              (multiple-value-bind (fields kind replaces)
                  (stack-wasm:read-wat-input
                   "(func $add (param i32 i32) (result i32) (i32.sub (local.get 0) (call $double (local.get 1))))"
                   :module s :redefine t)
                (declare (ignore kind))
                (stack-wasm:validate-fields fields s :replaces replaces))))
           :valid))
  (format t "~&~%  A module with four errors:~%")
  (indented *invalid-source*)
  (let ((bad (stack-wasm:read-wat *invalid-source*))
        (errors '()))
    (format t "~&  (validate-module bad) => ~a~%"
            (validation-text (lambda () (stack-wasm:validate-module bad))))
    (let* ((names nil)
           (c (block first-error
                (handler-bind ((stack-wasm:wasm-validation-error
                                 (lambda (c)
                                   (setf names (restart-names c))
                                   (return-from first-error c))))
                  (stack-wasm:validate-module bad)))))
      (format t "    restarts: ~{~(~a~)~^ ~}~%" names)
      (check "skip-field offered" (and (member 'stack-wasm:skip-field names) t) t)
      (check "message, index, path"
             (list (stack-wasm:wasm-validation-error-message c)
                   (idx-text (stack-wasm:wasm-validation-error-index c))
                   (stack-wasm:wasm-validation-error-path c))
             '("type mismatch" "0 ($g)" (:init 1))))
    (format t "~&  A handler that records each error and takes skip-field:~%")
    (let ((result (handler-bind ((stack-wasm:wasm-validation-error
                                   (lambda (c)
                                     (push (princ-to-string c) errors)
                                     (format t "    ~a~%" c)
                                     (invoke-restart 'stack-wasm:skip-field))))
                    (stack-wasm:validate-module bad))))
      (check "validate-module returns the module" (eq result bad) t)
      (check "every error, in the reference interpreter's order" (reverse errors)
             '("global 0 $g (init 1): type mismatch: expected [i32], got [i64] (line 5, column 3)"
               "func 1 $bad: i32.add (body 2): type mismatch: expected [i32 i32], got [i32 f32] (line 3, column 27)"
               "func 2 $two (body 1): type mismatch: expected [i64], got [i32] (line 4, column 3)"
               "export \"one\": duplicate export name (line 7, column 3)")))))

(defun run-demos ()
  (let ((*mismatches* 0)
        (*print-right-margin* 200))
    (format t "wasm-protocol ~a, wasm-backend-lisp ~a~%"
            (asdf:component-version (asdf:find-system "wasm-protocol"))
            (asdf:component-version (asdf:find-system "wasm-backend-lisp")))
    (let ((m (demo-module)))
      (demo-input m)
      (demo-wast)
      (demo-errors)
      (demo-binary)
      (demo-validate m)
      (demo-engine)
      (demo-debug)
      (demo-repl)
      (demo-snapshot)
      (demo-wasm3)
      (demo-wasm3b)
      (demo-wasm3c)
      (demo-wasm3d)
      (demo-repl3)
      (demo-wasm3e)
      (demo-forms)
      (demo-source))
    (format t "~&~%~d mismatch~a~%" *mismatches* (if (= *mismatches* 1) "" "es"))
    (zerop *mismatches*)))
