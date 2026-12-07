;;;; Sections 1 to 7: validation, output, dialects, formats, remote $ref,
;;;; schema-classes, conditions. Sections 8 to 10 and RUN-DEMOS are in report.lisp.

(in-package #:harness-demos-json-schema)

;;; 1. The order API ------------------------------------------------------------------

(defun print-json (value &optional (indent "    "))
  (dolist (line (uiop:split-string (json:encode value :indent 2) :separator '(#\Newline)))
    (out "~a~a~%" indent line)))

(defun demo-order ()
  (let* ((g (group "order"))
         (schema (group-schema g))
         (v (js:compile-validator schema)))
    (out "schemas/order-api.json: $id ~a, dialect ~(~a~)~%"
         (gethash "$id" schema) (js:validator-draft v))
    (out "Keywords: $defs, $ref (to $id \"user\", \"category\" and JSON pointers), $dynamicRef /~%")
    (out "$dynamicAnchor (a category tree), unevaluatedProperties (root, user, shipping,~%")
    (out "category), if/then/else (user kind, shipping method), dependentSchemas~%")
    (out "(giftMessage), prefixItems + contains / minContains / maxContains (tags), pattern,~%")
    (out "multipleOf, exclusiveMinimum, const, enum, format (an annotation here).~%")
    (out "~%COMPILE-VALIDATOR once; VALID-INSTANCE-P per document:~%~%")
    (out "  ~20a ~8a ~a~%" "document" "result" "why")
    (loop for inst across (gethash "instances" g)
          for id = (gethash "id" inst)
          for got = (and (js:valid-instance-p v (gethash "data" inst)) t)
          do (check got (first (expected inst nil nil)) (format nil "order/~a" id))
             (out "  ~20a ~8a ~@[~a~]~%" id (yes-no got) (gethash "note" inst)))
    (out "~%The first document:~%")
    (print-json (gethash "data" (group-instance g "person-ok")))
    ;; one validator, several threads
    (let* ((docs (vector (gethash "data" (group-instance g "company-pickup-ok"))
                         (gethash "data" (group-instance g "many-errors"))))
           (counts (make-array 4 :initial-element 0))
           (threads (loop for k below 4
                          collect (let ((k k))
                                    (bt:make-thread
                                     (lambda ()
                                       (dotimes (i 2000)
                                         (when (js:valid-instance-p v (svref docs (mod i 2)))
                                           (incf (svref counts k)))))
                                     :name (format nil "validate-~d" k))))))
      (mapc #'bt:join-thread threads)
      (out "~%The same validator in 4 threads, 2000 documents each (half valid):~%")
      (out "  valid per thread: ~{~d~^ ~}~%" (coerce counts 'list))
      (check (coerce counts 'list) '(1000 1000 1000 1000) "threads"))))

;;; 2. Error output -----------------------------------------------------------------

(defun print-basic (output)
  (out "  ~28a ~a~%  ~28a ~a~%" "instanceLocation" "error" "" "keywordLocation")
  (loop for e across (gethash "errors" output)
        do (out "  ~28a ~a~%  ~28a ~a~%"
                (let ((l (gethash "instanceLocation" e))) (if (string= l "") "\"\"" l))
                (gethash "error" e "")
                "" (gethash "keywordLocation" e))))

(defun print-detailed (unit depth)
  (out "  ~a~a  at ~a~@[: ~a~]~%" (make-string (* 2 depth) :initial-element #\Space)
       (let ((k (gethash "keywordLocation" unit))) (if (string= k "") "(root)" k))
       (let ((l (gethash "instanceLocation" unit))) (if (string= l "") "\"\"" l))
       (gethash "error" unit))
  (when (gethash "errors" unit)
    (loop for c across (gethash "errors" unit) do (print-detailed c (1+ depth)))))

(defun demo-output ()
  (let* ((g (group "order"))
         (v (js:compile-validator (group-schema g)))
         (bad (gethash "data" (group-instance g "many-errors"))))
    (out "many-errors:~%")
    (print-json bad)
    (multiple-value-bind (valid output) (js:evaluate-instance v bad :output :flag)
      (out "~%:flag   → valid ~a, ~a~%" valid (compact output)))
    (multiple-value-bind (valid output) (js:evaluate-instance v bad :output :basic)
      (declare (ignore valid))
      (out ":basic  → ~d units (each failing keyword, ancestors included):~%"
           (length (gethash "errors" output)))
      (print-basic output)
      (let ((via-ref (find-if (lambda (e) (search "/customer/id" (gethash "instanceLocation" e)))
                              (gethash "errors" output))))
        (when via-ref
          (out "~%One unit in full (reached through $ref \"user\"):~%")
          (print-json via-ref))))
    (out "~%:detailed for deep-category-slug (nested; one-child units collapse):~%")
    (multiple-value-bind (valid output)
        (js:evaluate-instance v (gethash "data" (group-instance g "deep-category-slug"))
                              :output :detailed)
      (declare (ignore valid))
      (print-detailed output 0)
      (let ((leaf (gethash "errors" output)))
        (when (and leaf (plusp (length leaf)))
          (out "  absoluteKeywordLocation: ~a~%"
               (gethash "absoluteKeywordLocation" (aref leaf 0)))))
      (out "  The grandchild's slug is checked by category's pattern: $dynamicRef in tree~%")
      (out "  resolved to the outermost $dynamicAnchor \"node\" in scope, the category.~%"))
    (out "~%VALIDATE-INSTANCE signals; the condition is a schema-protocol error:~%")
    (handler-case (js:validate-instance v bad)
      (js:json-schema-validation-error (e)
        (out "  ~s (typep SCHEMA-VALIDATION-ERROR: ~a)~%" (type-of e)
             (typep e 'sch:schema-validation-error))
        (let ((issues (sch:schema-validation-error-issues e)))
          (out "  ~d leaf issues (path → message):~%" (length issues))
          (dolist (i issues)
            (let ((m (sch:schema-issue-message i)))
              (out "    ~24a ~a~%" (format nil "~{~a~^/~}" (sch:schema-issue-path i))
                   (subseq m (+ 2 (or (search ": " m) -2))))))
          (check (and (js:json-schema-validation-error-output e) t) t "basic output on the condition"))))))

;;; 3. Dialects ---------------------------------------------------------------------

(defparameter *dialect-groups* '("ref-siblings" "const" "contains-min0" "tuple" "unevaluated"
                                 "dependencies"))
(defparameter *dialect-drafts* '("draft-04" "draft-07" "2019-09" "2020-12"))

(defun demo-dialects ()
  (out "The same schema and instance, with :draft for each dialect (no $schema in them).~%")
  (out "Cell: our result; ! marks a result that is not the spec's.~%~%")
  (out "  ~44a~{ ~9a~}~%" "schema / instance" *dialect-drafts*)
  (dolist (id *dialect-groups*)
    (let* ((g (group id))
           (inst (aref (gethash "instances" g) 0)))
      (out "  ~44a" (short (format nil "~a / ~a" (compact (group-schema g)) (gethash "id" inst)) 44))
      (dolist (d *dialect-drafts*)
        (let* ((got (our-result g inst d nil))
               (exp (first (expected inst d nil))))
          (check got exp (run-id g inst d nil))
          (out " ~9a" (format nil "~a~:[!~;~]" (yes-no got) (eq got exp)))))
      (out "~%    ~a~%" (gethash "note" inst))))
  ;; $schema wins over :draft
  (let ((v (js:compile-validator (parse "{\"$schema\": \"http://json-schema.org/draft-07/schema#\",
                                         \"const\": 1}")
                                 :draft :draft-04)))
    (out "~%$schema wins over :draft: draft-07 $schema with :draft :draft-04 → ~(~a~), const 2 ~a~%"
         (js:validator-draft v) (yes-no (js:valid-instance-p v 2)))
    (check (js:valid-instance-p v 2) nil "$schema wins"))
  ;; cross-draft $ref
  (let* ((reg (js:make-schema-registry))
         (legacy (parse "{\"$schema\": \"http://json-schema.org/draft-07/schema#\",
                          \"definitions\": {\"pos\": {\"minimum\": 0}},
                          \"$ref\": \"#/definitions/pos\", \"maximum\": 10}"))
         (root (parse "{\"$schema\": \"https://json-schema.org/draft/2020-12/schema\",
                        \"properties\": {\"old\": {\"$ref\": \"https://shop.example/legacy.json\"},
                                         \"new\": {\"$ref\": \"#/$defs/pos\", \"maximum\": 10}},
                        \"$defs\": {\"pos\": {\"minimum\": 0}}}")))
    (js:register-schema "https://shop.example/legacy.json" legacy :registry reg)
    (let ((v (js:compile-validator root :registry reg)))
      (out "~%Cross-draft $ref: a 2020-12 schema refers to a draft-07 document. Each keeps~%")
      (out "its own rules for \"$ref\": \"…\", \"maximum\": 10:~%")
      (dolist (doc '("{\"old\": 50}" "{\"new\": 50}" "{\"old\": -1}"))
        (out "  ~16a → ~a~%" doc (yes-no (js:valid-instance-p v (parse doc)))))
      (check (mapcar (lambda (d) (js:valid-instance-p v (parse d)))
                     '("{\"old\": 50}" "{\"new\": 50}" "{\"old\": -1}"))
             '(t nil nil) "cross-draft")))
  ;; draft-04 boolean exclusiveMaximum
  (out "~%exclusiveMaximum is a boolean in draft-04 and a number later:~%")
  (dolist (spec '(("{\"maximum\": 10, \"exclusiveMaximum\": true}" :draft-04)
                  ("{\"maximum\": 10, \"exclusiveMaximum\": true}" :2020-12)
                  ("{\"exclusiveMaximum\": 10}" :2020-12)
                  ("{\"exclusiveMaximum\": 10}" :draft-04)))
    (destructuring-bind (text draft) spec
      (out "  ~(~9a~) ~44a 10 → ~a~%" draft text
           (handler-case (yes-no (js:valid-instance-p (js:compile-validator (parse text) :draft draft) 10))
             (error (e) (format nil "~s: ~a" (type-of e) (short e 50))))))))

;;; 4. Formats ----------------------------------------------------------------------

(defparameter *format-groups* '("fmt-date-time" "fmt-email" "fmt-ipv4" "fmt-ipv6" "fmt-uri"
                                "fmt-idn-hostname"))

(defun known-gap (run-id)
  (let ((gaps (gethash "gaps" (cases))))
    (and gaps (gethash run-id gaps))))

(defun demo-formats ()
  (out "schema-protocol-json/formats installs ~d checkers: ~{~a~^ ~}~%"
       (hash-table-count js:*format-checkers*)
       (sort (loop for k being the hash-keys of js:*format-checkers* collect k) #'string<))
  (out "Each value against {\"format\": F}, 2020-12, with :format-assertion off and on.~%")
  (out "off: format is an annotation, so every string is valid. Cell ! = not the spec's answer.~%~%")
  (out "  ~13a ~38a ~8a ~10a~%" "format" "value" "off" "on")
  (dolist (id *format-groups*)
    (let ((g (group id)))
      (loop for inst across (gethash "instances" g)
            for off = (our-result g inst nil nil)
            for on = (our-result g inst nil t)
            for on-id = (run-id g inst nil t)
            for exp-on = (first (expected inst nil t))
            for gap = (and (not (eq on exp-on)) (known-gap on-id))
            do (check off (first (expected inst nil nil)) (run-id g inst nil nil))
               (if gap
                   (progn
                     (note-gap (subseq gap 0 (position #\: gap)))
                     (out "  ~13a ~38a ~8a ~10a known gap: ~a~%" (subseq id 4)
                        (short (compact (gethash "data" inst)) 38) (yes-no off)
                        (format nil "~a!" (yes-no on)) gap))
                   (progn
                     (check on exp-on on-id)
                     (out "  ~13a ~38a ~8a ~10a~%" (subseq id 4)
                          (short (compact (gethash "data" inst)) 38) (yes-no off)
                          (format nil "~a~:[!~;~]" (yes-no on) (eq on exp-on))))))))
  ;; a custom checker
  (js:register-format-checker "sku" (lambda (s) (cl-ppcre:scan "^[A-Z]{3}-[0-9]{3}$" s)))
  (let ((v (js:compile-validator (parse "{\"type\": \"array\", \"items\": {\"format\": \"sku\"}}")
                                 :format-assertion t)))
    (out "~%REGISTER-FORMAT-CHECKER \"sku\" (a cl-ppcre scan), :format-assertion t:~%")
    (dolist (doc '("[\"PEN-001\", \"INK-010\"]" "[\"PEN-001\", \"pen-1\"]" "[\"PEN-001\", 7]"))
      (out "  ~24a → ~a~%" doc (yes-no (js:valid-instance-p v (parse doc)))))
    (check (mapcar (lambda (d) (js:valid-instance-p v (parse d)))
                   '("[\"PEN-001\", \"INK-010\"]" "[\"PEN-001\", \"pen-1\"]" "[\"PEN-001\", 7]"))
           '(t nil t) "sku"))
  ;; format-assertion vocabulary from a meta-schema
  (let ((reg (js:make-schema-registry)))
    (js:register-schema "https://shop.example/meta/strict-formats"
                        (parse "{\"$schema\": \"https://json-schema.org/draft/2020-12/schema\",
                                 \"$id\": \"https://shop.example/meta/strict-formats\",
                                 \"$vocabulary\": {
                                   \"https://json-schema.org/draft/2020-12/vocab/core\": true,
                                   \"https://json-schema.org/draft/2020-12/vocab/applicator\": true,
                                   \"https://json-schema.org/draft/2020-12/vocab/validation\": true,
                                   \"https://json-schema.org/draft/2020-12/vocab/format-assertion\": true},
                                 \"$dynamicAnchor\": \"meta\"}")
                        :registry reg)
    (let ((v (js:compile-validator (parse "{\"$schema\": \"https://shop.example/meta/strict-formats\",
                                            \"format\": \"ipv4\"}")
                                   :registry reg)))
      (out "~%A custom meta-schema with the 2020-12 format-assertion vocabulary: format~%")
      (out "asserts without :format-assertion. \"256.1.1.1\" → ~a, \"10.0.0.1\" → ~a~%"
           (yes-no (js:valid-instance-p v "256.1.1.1")) (yes-no (js:valid-instance-p v "10.0.0.1")))
      (check (list (js:valid-instance-p v "256.1.1.1") (js:valid-instance-p v "10.0.0.1"))
             '(nil t) "format-assertion vocabulary"))))

;;; 5. Remote $ref ------------------------------------------------------------------

(defun print-server-log (&optional (indent "    "))
  (let ((log (take-server-log)))
    (if log
        (dolist (l log) (out "~aserver: ~a~%" indent l))
        (out "~aserver: no request~%" indent))
    (length log)))

(defun remote-results (v)
  (let ((g (group "remote")))
    (loop for inst across (gethash "instances" g)
          collect (list (gethash "id" inst) (and (js:valid-instance-p v (gethash "data" inst)) t)))))

(defun print-remote-results (v)
  (dolist (r (remote-results v))
    (out "    ~16a → ~a~%" (first r) (yes-no (second r)))))

(defun local-copy (uri)
  "The file the loopback server serves for URI, decoded."
  (read-json-file (project-file (format nil "schemas/remote/~a"
                                        (subseq uri (1+ (position #\/ uri :from-end t)))))))

(defun demo-remote ()
  (let ((schema (read-json-file (project-file "schemas/remote-order.json")))
        (expect '(("ok" t) ("zip-no-country" nil) ("bad-country" nil))))
    (out "schemas/remote-order.json: shipTo is {\"$ref\": \"http://127.0.0.1:~d/schemas/address.json\"};~%" *port*)
    (out "address.json refers to \"country.json\" next to it. The server is http-server-protocol~%")
    (out "on Hunchentoot at 127.0.0.1:~d; it logs every request.~%" *port*)
    (take-server-log)
    ;; a) offline default
    (out "~%a) Default resolver (offline): COMPILE-VALIDATOR refuses, nothing is fetched.~%")
    (block offline
      (handler-bind ((js:json-schema-ref-error
                       (lambda (e)
                         (out "    ~s~%    ~a~%" (type-of e) e)
                         (out "    restarts at the signal: ~{~(~a~)~^, ~}~%"
                              (mapcar #'restart-name
                                      (remove-if-not (lambda (r) (member (restart-name r)
                                                                         '(use-value js:register-schema)))
                                                     (compute-restarts e))))
                         (return-from offline))))
        (js:compile-validator schema)
        (out "    compiled?!~%")))
    (check (print-server-log) 0 "offline: no request")
    ;; b) register-schema restart
    (out "~%b) HANDLER-BIND invokes REGISTER-SCHEMA with a local copy of each document:~%")
    (let ((v (handler-bind ((js:json-schema-ref-error
                              (lambda (e)
                                (let ((uri (js:json-schema-ref-error-ref e)))
                                  (out "    ref-error ~a → (invoke-restart 'register-schema <copy>)~%" uri)
                                  (invoke-restart 'js:register-schema (local-copy uri))))))
               (js:compile-validator schema))))
      (print-remote-results v)
      (check (remote-results v) expect "register-schema restart"))
    (check (print-server-log) 0 "register-schema: no request")
    ;; c) use-value restart
    (out "~%c) USE-VALUE with the schema true: any address passes.~%")
    (let ((v (handler-bind ((js:json-schema-ref-error
                              (lambda (e)
                                (out "    ref-error ~a → (invoke-restart 'use-value t)~%"
                                     (js:json-schema-ref-error-ref e))
                                (invoke-restart 'use-value t))))
               (js:compile-validator schema))))
      (print-remote-results v)
      (check (remote-results v) '(("ok" t) ("zip-no-country" t) ("bad-country" t)) "use-value"))
    ;; d) http resolver
    (out "~%d) MAKE-HTTP-RESOLVER :allowed-hosts (\"127.0.0.1\"), over http-backend-async:~%")
    (let* ((resolver (js:make-http-resolver :allowed-hosts '("127.0.0.1")))
           (v (js:compile-validator schema :resolver resolver)))
      (check (print-server-log) 2 "http: two documents fetched")
      (print-remote-results v)
      (check (remote-results v) expect "http resolver")
      (js:compile-validator schema :resolver resolver)
      (out "    compiled again with the same resolver (its cache):~%")
      (check (print-server-log "      ") 0 "http: cached")
      (js:compile-validator schema :resolver (js:make-http-resolver :allowed-hosts '("127.0.0.1")))
      (out "    a new resolver fetches again:~%")
      (check (print-server-log "      ") 2 "http: new resolver"))
    ;; e) host not allowed
    (out "~%e) :allowed-hosts (\"schemas.shop.example\"): 127.0.0.1 is refused before any request.~%")
    (handler-case (js:compile-validator schema :resolver (js:make-http-resolver
                                                          :allowed-hosts '("schemas.shop.example")))
      (js:json-schema-ref-error (e) (out "    ~s: ~a~%" (type-of e) e)))
    (check (print-server-log) 0 "allow-list: no request")
    ;; f) 404
    (out "~%f) A $ref to a document the server does not have:~%")
    (handler-case (js:compile-validator
                   (obj "$ref" (format nil "http://127.0.0.1:~d/schemas/missing.json" *port*))
                   :resolver (js:make-http-resolver :allowed-hosts '("127.0.0.1")))
      (js:json-schema-ref-error (e) (out "    ~s: ~a~%" (type-of e) e)))
    (print-server-log)
    ;; g) size limit
    (out "~%g) big.json is a valid 200 KB schema. :max-bytes 65536 refuses it, the default 4 MB~%")
    (out "   takes it:~%")
    (let ((big (obj "$ref" (format nil "http://127.0.0.1:~d/schemas/big.json" *port*))))
      (handler-case (js:compile-validator big :resolver (js:make-http-resolver
                                                         :allowed-hosts '("127.0.0.1")
                                                         :max-bytes 65536))
        (js:json-schema-limit-error (e) (out "    ~s: ~a~%" (type-of e) (short e 100))))
      (print-server-log)
      (let ((v (js:compile-validator big :resolver (js:make-http-resolver :allowed-hosts '("127.0.0.1")))))
        (out "    default: compiled; {} → ~a, [] → ~a~%" (yes-no (js:valid-instance-p v (obj)))
             (yes-no (js:valid-instance-p v #())))
        (print-server-log)))))

;;; 6. Schema-classes ---------------------------------------------------------------

(defparameter *customer-schema*
  "{\"$schema\": \"https://json-schema.org/draft/2020-12/schema\",
    \"title\": \"customer\",
    \"type\": \"object\",
    \"required\": [\"id\", \"name\", \"address\"],
    \"properties\": {
      \"id\": {\"type\": \"string\", \"pattern\": \"^u_[0-9a-z]{6}$\"},
      \"name\": {\"type\": \"string\", \"minLength\": 1, \"maxLength\": 80},
      \"age\": {\"type\": \"integer\", \"minimum\": 0, \"default\": 0},
      \"tier\": {\"enum\": [\"basic\", \"gold\"]},
      \"address\": {\"$ref\": \"#/$defs/address\"},
      \"contact\": {\"oneOf\": [{\"type\": \"string\", \"pattern\": \"@\"},
                               {\"type\": \"string\", \"pattern\": \"^[+]?[0-9 ]+$\"}]},
      \"tags\": {\"type\": \"array\", \"items\": {\"type\": \"string\"}, \"uniqueItems\": true}
    },
    \"additionalProperties\": false,
    \"$defs\": {
      \"address\": {\"title\": \"address\", \"type\": \"object\", \"required\": [\"city\"],
                    \"properties\": {\"city\": {\"type\": \"string\", \"minLength\": 1},
                                     \"zip\": {\"type\": \"string\", \"maxLength\": 10}},
                    \"additionalProperties\": false}}}")

(defun slot-summary (class)
  (mapcar (lambda (s) (format nil "~(~a~) ~(~s~)" (closer-mop:slot-definition-name s)
                              (closer-mop:slot-definition-type s)))
          (closer-mop:class-direct-slots class)))

(defun try-parse (class text)
  (handler-case
      (let ((o (sch:parse class (parse text))))
        (format nil "ok: ~a" (short (compact (sch:dump o)) 70)))
    (sch:schema-validation-error (e)
      (format nil "~(~a~): ~{~a~^; ~}" (type-of e)
              (mapcar (lambda (i) (short (format nil "~{~a~^.~} ~a" (sch:schema-issue-path i)
                                                 (sch:schema-issue-message i))
                                         60))
                      (sch:schema-validation-error-issues e))))))

(defun demo-classes ()
  (let* ((source (parse *customer-schema*))
         (class (js:compile-schema source)))
    (out "COMPILE-SCHEMA on a 2020-12 customer schema ($defs address, pattern, enum, oneOf,~%")
    (out "uniqueItems, additionalProperties false) → ~s, metaclass ~(~a~)~%"
         (class-name class) (class-name (class-of class)))
    (out "  slots: ~{~a~^, ~}~%" (slot-summary class))
    (let ((addr (find-class (closer-mop:slot-definition-type
                             (find "ADDRESS" (closer-mop:class-direct-slots class)
                                   :key (lambda (s) (symbol-name (closer-mop:slot-definition-name s)))
                                   :test #'string=))
                            nil)))
      (when addr (out "  ~s slots: ~{~a~^, ~}~%" (class-name addr) (slot-summary addr))))
    (out "~%SCHEMA-PROTOCOL:PARSE with the class:~%")
    (dolist (case '(("good" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"tier\": \"gold\", \"contact\": \"+47 123\", \"tags\": [\"vip\"]}" t)
                    ("default age" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}}" t)
                    ("bad id" "{\"id\": \"ada\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}}" nil)
                    ("bad nested" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"\"}}" nil)
                    ("extra key" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"x\": 1}" nil)
                    ("oneOf none" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"contact\": \"call me\"}" nil)
                    ("tags twice" "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"tags\": [\"a\", \"a\"]}" nil)))
      (destructuring-bind (label text good) case
        (let ((r (try-parse class text)))
          (check (and (uiop:string-prefix-p "ok:" r) t) good (format nil "parse ~a" label))
          (out "  ~12a → ~a~%" label r))))
    (out "~%EMIT back (2020-12):~%")
    (let ((emitted (js:emit class :draft :2020-12)))
      (print-json emitted)
      (let ((meta (js:compile-validator (obj "$ref" (js:draft-uri :2020-12)))))
        (out "  valid against the 2020-12 meta-schema: ~a~%"
             (js:valid-instance-p meta (js:normalize-json emitted)))
        (check (js:valid-instance-p meta (js:normalize-json emitted)) t "emitted meta-valid"))
      (out "~%The source schema and the emitted one as validators, same documents:~%")
      (let ((a (js:compile-validator source))
            (b (js:compile-validator (js:normalize-json emitted))))
        (dolist (doc (list "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}}"
                           "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"contact\": \"call me\"}"
                           "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\"}, \"tags\": [\"a\", \"a\"]}"
                           "{\"id\": \"u_ada001\", \"name\": \"Ada\", \"address\": {\"city\": \"Oslo\", \"zip\": \"01234567890\"}}"))
          (let ((ra (js:valid-instance-p a (parse doc))) (rb (js:valid-instance-p b (parse doc))))
            (out "  source ~8a emitted ~8a ~a~%" (yes-no ra) (yes-no rb) (short doc 60))
            (if (eq ra rb)
                (check ra rb (format nil "source vs emitted ~a" doc))
                (progn (note-gap "schema-protocol-json#19")
                       (out "    known gap, schema-protocol-json#19: emit drops oneOf / uniqueItems~%")))))
        (out "  The class itself rejects both (PARSE above): its validator keeps the source~%")
        (out "  keywords. The emitted schema has only what the slots say: contact is anyOf of~%")
        (out "  two plain strings, tags has no uniqueItems.~%")))
    (let ((d7 (js:emit class :draft :draft-07)))
      (out "~%EMIT :draft :draft-07 → $schema ~a, shared classes under ~{~a~}~%"
           (gethash "$schema" d7)
           (loop for k in '("definitions" "$defs") when (gethash k d7) collect k)))))

;;; 7. Conditions on bad schemas and deep instances ------------------------------------

(defun show-condition (label thunk)
  (handler-case (progn (funcall thunk) (out "  ~a → no condition~%" label))
    (error (e) (out "  ~a~%    → ~s: ~a~%" label (type-of e) (short e 90)))))

(defun nested (depth)
  (let ((v 1)) (dotimes (i depth v) (setf v (vector v)))))

(defun demo-conditions ()
  (out "Untrusted schemas and instances end in a condition, not a crash:~%")
  (show-condition "pattern \"(\" (not ECMA-262)"
                  (lambda () (js:compile-validator (parse "{\"pattern\": \"(\"}"))))
  (show-condition "\"$ref\": 5"
                  (lambda () (js:compile-validator (parse "{\"$ref\": 5}"))))
  (show-condition "$ref chain back to itself"
                  (lambda () (js:valid-instance-p
                              (js:compile-validator
                               (parse "{\"$defs\": {\"a\": {\"$ref\": \"#/$defs/b\"}, \"b\": {\"$ref\": \"#/$defs/a\"}}, \"$ref\": \"#/$defs/a\"}"))
                              1)))
  (let ((deep (parse "{\"$defs\": {\"t\": {\"items\": {\"$ref\": \"#/$defs/t\"}}}, \"$ref\": \"#/$defs/t\"}")))
    (out "  Depth counts schema evaluations: here $ref then items, two per array level.~%")
    (let ((v (js:compile-validator deep :max-depth 64)))
      (dolist (n '(20 31 32 100))
        (out "  array nested ~3d deep, :max-depth 64 → ~a~%" n
             (handler-case (yes-no (js:valid-instance-p v (nested n)))
               (js:json-schema-limit-error (e) (format nil "~s~%      ~a" (type-of e) e)))))))
  ;; unknown dialect + use-value
  (out "~%$schema \"https://shop.example/meta/unknown\": HANDLER-BIND invokes USE-VALUE :draft-07.~%")
  (let ((v (handler-bind ((js:json-schema-unknown-dialect
                            (lambda (e)
                              (out "  ~s ~a → (invoke-restart 'use-value :draft-07)~%"
                                   (type-of e) (js:json-schema-unknown-dialect-uri e))
                              (invoke-restart 'use-value :draft-07))))
             (js:compile-validator (parse "{\"$schema\": \"https://shop.example/meta/unknown\",
                                            \"items\": [{\"type\": \"integer\"}], \"additionalItems\": false}")))))
    (out "  dialect ~(~a~); items as an array (draft-07 tuple): [1] → ~a, [1, 2] → ~a~%"
         (js:validator-draft v) (yes-no (js:valid-instance-p v #(1))) (yes-no (js:valid-instance-p v #(1 2))))
    (check (list (js:valid-instance-p v #(1)) (js:valid-instance-p v #(1 2))) '(t nil) "use-value draft-07"))
  ;; unknown vocabulary + continue
  (out "~%A meta-schema that requires an unknown vocabulary: HANDLER-BIND invokes CONTINUE.~%")
  (let ((reg (js:make-schema-registry)))
    (js:register-schema "https://shop.example/meta/money"
                        (parse "{\"$schema\": \"https://json-schema.org/draft/2020-12/schema\",
                                 \"$id\": \"https://shop.example/meta/money\",
                                 \"$vocabulary\": {
                                   \"https://json-schema.org/draft/2020-12/vocab/core\": true,
                                   \"https://json-schema.org/draft/2020-12/vocab/applicator\": true,
                                   \"https://json-schema.org/draft/2020-12/vocab/validation\": true,
                                   \"https://shop.example/vocab/money\": true}}")
                        :registry reg)
    (let ((v (handler-bind ((js:json-schema-unknown-vocabulary
                              (lambda (e)
                                (out "  ~s ~a → (continue)~%" (type-of e)
                                     (js:json-schema-unknown-vocabulary-uri e))
                                (continue e))))
               (js:compile-validator (parse "{\"$schema\": \"https://shop.example/meta/money\",
                                              \"type\": \"number\", \"minimum\": 0}")
                                     :registry reg))))
      (out "  compiled; -1 → ~a, 5 → ~a~%" (yes-no (js:valid-instance-p v -1))
           (yes-no (js:valid-instance-p v 5))))))
