(in-package #:harness-demos-xml)

(defun read-document (text)
  "Keep the doctype without loading its external subset."
  (handler-bind ((xml:xml-external-dtd-refused #'continue))
    (xml:decode text)))

(defun run-demos ()
  "Recover from an external subset refusal and reject an unknown entity."
  (xml-backend-native:use-native-backend)
  (let* ((document (read-document "<!DOCTYPE score PUBLIC 'Example' 'score.dtd'><score/>"))
         (doctype (find-if #'xml:xml-doctype-p (xml:xml-document-children document))))
    (assert (xml:document-root-element document))
    (assert (equal "Example" (xml:xml-doctype-public-id doctype)))
    (assert (equal "score.dtd" (xml:xml-doctype-system-id doctype)))
    (format t "~&Kept doctype: ~A PUBLIC ~S ~S~%"
            (xml:xml-doctype-name doctype)
            (xml:xml-doctype-public-id doctype)
            (xml:xml-doctype-system-id doctype)))
  (handler-case
      (progn (read-document "<score>&unknown;</score>")
        (error "Expected an unknown entity error."))
    (xml:xml-entity-error () (write-line "Unknown entity still rejected.")))
  t)
