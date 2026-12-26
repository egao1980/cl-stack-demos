(in-package #:harness-demos-xml)

(defun read-document (text)
  "Keep the doctype without loading its external subset."
  (handler-bind ((xml:xml-external-dtd-refused #'continue))
    (xml:decode text)))

(defun write-doctype ()
  "Write a MusicXML document with its doctype, read it back, and refuse bad identifiers."
  (let* ((document (xml:make-xml-document
                    :children (list (xml:make-xml-doctype
                                     "score-partwise"
                                     :public-id "-//Recordare//DTD MusicXML 4.0 Partwise//EN"
                                     :system-id "http://www.musicxml.org/dtds/partwise.dtd")
                                    (xml:make-xml-element "score-partwise" '(("version" . "4.0"))))))
         (text (xml:encode document))
         (back (find-if #'xml:xml-doctype-p (xml:xml-document-children (read-document text)))))
    (format t "~&Written: ~A~%" text)
    (assert (equal "score-partwise" (xml:xml-doctype-name back)))
    (assert (equal "http://www.musicxml.org/dtds/partwise.dtd" (xml:xml-doctype-system-id back))))
  (loop for arguments in '(("r><evil/")
                           ("r" :public-id "Example")
                           ("r" :system-id "a\"b'c"))
        do (handler-case (progn (apply #'xml:make-xml-doctype arguments)
                           (error "Expected a refusal of ~S." arguments))
             (xml:xml-encode-error (e) (format t "Refused: ~A~%" (xml:xml-error-message e))))))

(defun run-demos ()
  "Write a doctype, recover from an external subset refusal and reject an unknown entity."
  (xml-backend-native:use-native-backend)
    (write-doctype)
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
