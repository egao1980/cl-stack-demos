(defpackage #:harness-demos-schema-union/order
  (:documentation "The classes of the order schema. Uses no package: a property named log would
make an accessor cl:log.")
  (:use)
  (:export #:order #:payment #:card #:transfer))

(defpackage #:harness-demos-schema-union
  (:use #:cl)
  (:import-from #:schema-protocol
                #:defschema #:parse #:validate #:validp #:validate-object-as
                #:schema-issue #:schema-validation-error
                #:schema-validation-error-issues #:schema-issue-path
                #:schema-issue-message)
  (:import-from #:schema-protocol-json #:compile-schema)
  (:import-from #:harness-demos-schema-union/order #:order #:payment #:card #:transfer)
  (:export #:run-demos))
